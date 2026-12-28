# A booking that is paid online. The places are its own while the person pays, and Payment says when that is over:
# with the money, or because Stripe takes no more for it.
module Booking::Paid
  extend ActiveSupport::Concern

  REMIND_BEFORE = 3.days

  included do
    has_many :payments, as: :payable, dependent: :restrict_with_exception

    scope :unpaid, -> { without_money.confirmed }
    # A transfer that was on its way can still come.
    scope :given_up_unpaid, -> { without_money.cancelled.where(cancelled_at: 90.days.ago..).where.not(confirmed_at: nil).where.not(contact_id: nil) }
    scope :without_money, -> { where(way_to_pay: Activity::Places::WAYS_TO_PAY_LATER).where.not(id: Payment.money_succeeded.where.not(id: Refund.where(reason: Refund::NOT_ACCEPTED).select(:payment_id)).where(payable_type: name).select(:payable_id)) }

    # Opens the page to pay. It goes through Stripe when somebody comes back from PayPay or from their bank, so it
    # lasts less than the link of the booking.
    generates_token_for :paying, expires_in: 1.hour
  end

  class_methods do
    def remind_to_pay
      unpaid.where(activity: Activity.upcoming.not_cancelled).where.not(id: Booking::Message.payment_reminder.select(:booking_id)).includes(:activity)
        .select { it.activity.pay_ends_at.between?(Time.current, REMIND_BEFORE.from_now) }.each(&:remind_to_pay)
    end
  end

  def ways_on_offer = activity.ways_on_offer - [*(Activity::Places::ONLINE if Payment.kinds_for(price_now.to_i).none?)]

  def online? = ways_on_offer.include?(Activity::Places::ONLINE)
  def ready_to_pay? = !late && online? && !obstacle && !mail_question
  def paying? = payments.any?(&:under_way?)

  # The last step, for whoever pays online: what comes next is the page to pay.
  def go_to_pay(seen:, consent: nil)
    change do
      next refuse(late) if late
      next refuse(:other_total) unless seen.to_i == total
      next refuse(:way_to_pay) unless online?
      next refuse(obstacle) if obstacle

      agree_to_mail(consent) || refuse(:mail_not_accepted)
    end
  end

  # Before Stripe is asked, or the places could be given to somebody else while its answer is on the way. False when
  # it cannot be paid now.
  def begin_payment(way, seen: total)
    payment = nil
    change do
      next refuse(late) if late
      next refuse(:other_total) unless seen.to_i == total
      next refuse(obstacle) if obstacle
      next refuse(:mail_not_accepted) if mail_question
      next refuse(:too_many_cards) if payments.any?(&:too_many_cards?)

      payment = payments.under_way.first || new_payment
      next refuse(:payment_ending) if payment.persisted? && payment.ending?
      next refuse(:way_to_pay) unless payment.ways.include?(way)

      mark_as_test if payment.test_data
      payment.update! way:
    end && payment
  end

  # A payment that comes too late takes a place that is still free. Nobody has to ask for the money of the others.
  def paid(payment)
    change do
      if payment.amount == total && (expects_payment?(payment) || takes_place_after_all?) then confirm_with(Activity::Places::ONLINE, payment:)
      else return_payment payment
      end
    end
  end

  # Money that a member was given, or saw in the account. Whoever paid before the activity gets the order details.
  # Whoever had cancelled in time gets it back. Somebody can have sent more than the total, before taking out a place.
  def money_came(way:, received_at:, seen:, by:, amount: total)
    change do
      next refuse(:changed_meanwhile) if seen.to_i != total || (!unpaid? && !given_up_unpaid?)
      next refuse(:way_to_pay) unless way.in?(Payment::BY_HAND)

      amount = amount.to_i
      if amount < [total, 1].max
        errors.add :total, :too_little, message: I18n.t("gestio.payments.refusals.too_little", locale: :ca)
        next false
      end

      payment = new_money(way:, received_at:, by:, amount:)
      unless payment.save
        errors.merge! payment.errors
        next false
      end

      messages.create!(kind: "money_received", payment:) if order_details_due?(payment)
      payment.return_money "cancelled" if cancelled? && (moved? || cancelled_at.before?(activity.refund_ends_at))
      true
    end
  end

  def payment_cancelled(_payment)
    change { (held? && hold.over? && payments.under_way.none?) ? release : true }
  end

  # Another booking of the same browser comes instead of this one. Money can still arrive for it.
  # The places go to the new booking, so nobody else is offered them first.
  def make_way = payments.any? ? give_up(pieces, by: nil) : destroy!

  def unpaid? = confirmed? && !free? && way_to_pay != Activity::Places::ONLINE && last_payment.nil?

  def given_up_unpaid? = cancelled? && !!confirmed_at && !!contact && way_to_pay.in?(Activity::Places::WAYS_TO_PAY_LATER) && last_payment.nil?

  # The date to pay has passed. Whoever signed up after it is late from the first moment.
  def late_to_pay? = activity.pay_ends_at.to_date.past? || !activity.pay_ends_at.after?(confirmed_at)
  def overdue? = unpaid? && late_to_pay?

  def remind_to_pay
    with_lock do
      next unless unpaid? && !late_to_pay? && email_address && messages.payment_reminder.none?

      messages.create! kind: "payment_reminder"
    end
  end

  # Also those that were taken out after it was paid.
  def pieces_of(payment) = [*attendees, *products].select { it.cancelled_at.nil? || it.cancelled_at.after?(payment.created_at) }

  def returned_payments = payments.select(&:not_accepted?)
  def kept_payments = payments.select(&:money_succeeded?) - returned_payments
  def last_payment = kept_payments.max_by(&:received_at)

  private

  # The law asks for them when somebody pays for what is still to come.
  def order_details_due?(payment) = confirmed? && payment.received_at.to_date < activity.starts_at.to_date && !activity.cancelled? && email_address

  def new_money(way:, received_at:, by:, amount: total) = payments.new(amount:, accepts: [], way:, received_at:, received_by: by, status: "succeeded", state: "done", test_data: test_data || activity.test_data)

  def new_payment
    payments.new(amount: total, accepts: Payment.kinds_for(total), due_at: hold.ends_at, test_data: test_data || StripeGateway.test?)
  end

  # What was paid with invented money is deleted before the site opens.
  def mark_as_test = [self, *attendees, *products].each { it.update! test_data: true }

  # Whoever chose to pay later can have finished paying online too.
  def expects_payment?(payment) = held? || offered? || (confirmed? && !activity.cancelled? && way_to_pay != Activity::Places::ONLINE && kept_payments.excluding(payment).none?)

  # Those who wait have been offered what was free already.
  def takes_place_after_all? = missed_the_places? && contact.present? && code_left? && !child_signed_up?(without: self) && Activity::Capacity.of(activity).fits?(self)

  def missed_the_places? = lapsed? && !activity.cancelled? && !activity.finished?

  # Says whether there was any.
  def end_payments = payments.under_way.each(&:end_now).any?

  def return_payment(payment)
    full = missed_the_places? && payment.amount == total && code_left?
    payment.return_money(full ? "places_full" : "not_expected")
    messages.create!(kind: "payment_returned", payment:)
    payment.board_notices.create! kind: "payment_returned"
  end
end
