# What somebody pays online: a booking, a pack of lessons or a donation. The page to pay, the script of Stripe and Payment ask only
# what is here. The model defines
#
#   total             in yen
#   late              why its time to be paid is over, or nil
#   contact           who is owed what goes back
#   obstacle          why the Casal cannot take the money now, or nil
#   mail_question     the consent that is still missing, or nil
#   payment_ends_at   until when a payment that begins now can be tried
#   online?           whether there is a way to pay it online
#   paid_already?     whether another window has nothing left to pay
#   link_over?        whether its link has stopped opening it
#   name_for_board    what it is, for the workspace
#   messages, test_data
#   paid, payment_cancelled   what Payment calls
#
# One that has no page of its own gives nobody its link.
module Payable
  extend ActiveSupport::Concern

  TYPES = %w[Booking Donation LessonPack]
  # What a list for the board reads of each.
  SHOWN_TO_BOARD = {"Booking" => {activity: :current_editions}, "LessonPack" => :contact, "PastSale" => :contact}

  included do
    has_many :payments, as: :payable, dependent: :restrict_with_exception

    # Opens the page to pay. It goes through Stripe when somebody comes back from PayPay or from their bank, so it
    # lasts less than the link of what is paid.
    generates_token_for :paying, expires_in: 1.hour
    # Opens this one alone, and signs nobody in.
    generates_token_for :link
  end

  class_methods do
    def from_link(secret) = find_by_token_for(:link, secret)&.then { it unless it.link_over? }
  end

  class << self
    def from_door(secret) = TYPES.lazy.filter_map { it.constantize.find_by_token_for(:paying, secret) }.first

    def named(key)
      type, id = key.to_s.split("/")
      type.constantize.find_by(id:) if type.in?(TYPES)
    end

    # Before a list for the board shows what each of these payments was for.
    def load_for(payments)
      preload payments, :payable
      payments.map(&:payable).group_by { it.class.name }.each { |type, payables| preload payables, SHOWN_TO_BOARD[type] if SHOWN_TO_BOARD[type] }
    end

    private

    def preload(records, associations) = ActiveRecord::Associations::Preloader.new(records:, associations:).call
  end

  # Who paid, for the board. Nil once the person was deleted.
  def label = name

  # Why a member can give its money back.
  def reasons_to_return = Refund::BY_MEMBER

  # What the title of its page says.
  def stage = state

  def secret = generate_token_for(:link)
  def key_to_pay = "#{self.class.name}/#{id}"

  def ready_to_pay? = !late && online? && !obstacle && !mail_question
  def paying? = payments.any?(&:under_way?)

  # Before Stripe is asked, or what is paid could be given to somebody else while its answer is on the way.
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

  def returned_payments = payments.select(&:not_accepted?)
  def kept_payments = payments.select(&:money_succeeded?) - returned_payments
  def payments_with_order_details = payments.select { it.money_succeeded? && it.order_details.attached? }
  def last_payment = kept_payments.max_by(&:received_at)

  def refunded(refund) = messages.create!(kind: "refunded", refund:)
  def refund_by_hand(refund) = messages.create!(kind: "refund_by_hand", refund:)

  private

  # One write transaction, which is false when its block is.
  def change
    transaction do
      lock!
      errors.clear
      !!yield
    end
  end

  def new_payment
    payments.new(amount: total, accepts: Payment.kinds_for(total), due_at: payment_ends_at, test_data: test_data || StripeGateway.test?)
  end

  # What was paid with invented money is deleted before the site opens.
  def mark_as_test = update!(test_data: true)

  def end_payments = payments.under_way.each(&:end_now).any?

  # The name of the person is in the file, and a note can speak of them. The amounts stay in the rows.
  def forget_words_of_payments
    payments.each { it.order_details_attachment&.destroy! }
    Refund.where(payment: payments).update_all note: nil
  end

  def refuse(reason, **)
    errors.add(:base, reason, **)
    false
  end

  def send_back(payment, reason)
    payment.return_money reason
    messages.create!(kind: "payment_returned", payment:)
    payment.board_notices.create! kind: "payment_returned"
  end
end
