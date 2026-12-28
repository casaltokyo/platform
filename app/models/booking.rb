# The places that somebody asks for in an activity, for one or several people, and the products that go with
# them. A booking is
#
#   held       while the person reads the last screen or pays
#   waiting    in the list of an activity that is full
#   offered    when a place for it became free, until the person answers
#   confirmed  when the places are theirs
#   lapsed     when nobody answered or finished in time
#   cancelled  when the person or the board gave it up, or the activity was cancelled before it was confirmed
#
# Every change is one write transaction. SQLite lets in one at a time, so the places are counted there, from
# what is read again inside it, and no counter is kept. A change that cannot be done is false, with an error.
class Booking < ApplicationRecord
  include Importable
  include Sensitive
  include WaitingList
  include Form
  include SavedChildren
  include Payable
  include Paid
  include Refunds
  include Coded
  include ByHand

  HELD_FOR = 30.minutes
  UNCONFIRMED = %w[held offered]
  TAKES_PLACES = [*UNCONFIRMED, "confirmed"]
  OVER = %w[lapsed cancelled]

  belongs_to :activity
  belongs_to :contact, optional: true
  belongs_to :cancelled_by, class_name: "Member", optional: true
  has_many :attendees, dependent: :destroy, inverse_of: :booking
  has_many :products, class_name: "Booking::Product", dependent: :destroy, inverse_of: :booking
  has_many :messages, class_name: "Booking::Message", dependent: :destroy, inverse_of: :booking
  has_many :notice_deliveries, class_name: "GuestNotice::Delivery", dependent: :delete_all, inverse_of: :booking
  has_one :hold, class_name: "Booking::Hold", dependent: :destroy, inverse_of: :booking

  accepts_nested_attributes_for :attendees, :products

  enum :state, [*TAKES_PLACES, "waiting", *OVER].index_by(&:itself)

  encrypts :name, :phone

  normalizes :name, :phone, with: Contact::TIDY
  normalizes :email_address, with: -> { Identity.normalize_value_for(:email_address, it).presence }

  validates :language, inclusion: Edition::LANGUAGES
  validates :way_to_pay, inclusion: [*Activity::Places::WAYS_TO_PAY_LATER, Activity::Places::ONLINE], allow_nil: true
  # What the person writes, asked only when it is written: the activity can ask for something else later.
  with_options on: :answers do
    validates :email_address, presence: true
    validates :phone, presence: true, if: -> { activity.asks? :phone }
  end
  with_options on: %i[answers by_hand] do
    validates :name, presence: true, length: {maximum: 100}
    validates :email_address, format: {with: URI::MailTo::EMAIL_REGEXP, allow_nil: true}, length: {maximum: Identity::LONGEST_ADDRESS}
    validates :phone, format: Contact::PHONE, allow_nil: true
  end
  validate -> { errors.add :base, :nobody if attendees.none? && (products.none? || activity.bands_on_offer.any?) }, on: %i[answers by_hand]

  before_validation -> { self.test_data ||= activity.test_data }, on: :create

  scope :taking_places, -> { where(state: TAKES_PLACES) }
  scope :unconfirmed, -> { where(state: UNCONFIRMED) }
  scope :pending, -> { where.not(state: OVER).joins(:activity).merge(Activity.where.not(ends_at: ..Time.current)) }

  # With its hold in one query: between two, somebody can confirm it in another tab.
  def self.from_link(secret) = eager_load(:hold).scoping { super }

  # Money that still has to go back needs somebody to go to.
  def self.forget_old
    settled.joins(:activity).merge(Activity.where(ends_at: ..Retention::PARTICIPATION.ago)).where.not(id: RefundRequest.waiting.select(:booking_id))
      .and(%i[contact_id name email_address].map { where.not(it => nil) }.reduce(:or)).includes(:activity).find_each.reject(&:owed_after_cancelling?).each(&:forget_person).size
  end

  # False with the error full when there is no place for all of them. The person can then wait.
  def take_places
    answered_change do
      # Nothing runs when a sign-up opens, and those who wait already come first.
      activity.follow_bookings
      # Asked once: its time can end between the count and here.
      begun = begun_before
      next refuse(:full) unless capacity(without: begun).fits?(self)
      next false unless use_code(without: begun)

      begun&.make_way
      keep_contact
      charge
      update! state: "held"
      keep_places_until HELD_FOR.from_now
    end
  end

  # way_to_pay is for what is paid later, and seen the total that the person read. The same click twice is not
  # refused.
  def confirm(way_to_pay: nil, seen: total, consent: nil)
    change do
      next true if confirmed?
      next refuse(:too_late) unless holding?
      next refuse(ended) if ended
      next refuse(:other_total) unless seen.to_i == total
      next refuse(:way_to_pay) unless free? || activity.ways_to_pay_later.include?(way_to_pay)
      next refuse(obstacle) if obstacle
      next refuse(:mail_not_accepted) unless agree_to_mail(consent)

      # Whoever began to pay online can still finish it in another window.
      end_payments
      confirm_with (way_to_pay unless free?)
    end
  end

  # What a member has read of it. Money that has come since then is not given back by an old page, and nobody loses
  # their place by one from before they got more time to pay.
  def standing = [state, *("overdue" if overdue?), unpaid? ? "unpaid" : "settled"].join(" ")

  # seen is the state or the standing that was read: whoever declines an offer in an old page can have confirmed it
  # since. reason is why somebody who cancels after the date asks for the money.
  def cancel(by: nil, seen: nil, reason: nil)
    change do
      next refuse(:changed_meanwhile) if given_up? || (seen && !seen.in?([state, standing]))

      give_up_and_tell(pieces, by:, reason:)
    end
  end

  # Some of the people or the products. Without any left, the booking is cancelled. Products do not stay when the
  # last person goes.
  def take_out(*gone, by: nil, reason: nil)
    change do
      now = pieces.select { it.in? gone }
      next refuse(:changed_meanwhile) if given_up? || now.size < gone.size
      # The amount that is being paid cannot change.
      next refuse(:changed_meanwhile) if held? && payments.under_way.any? && now.size < pieces.size

      left = pieces - now
      next refuse(:nobody_left) if left.any? && now.any?(Attendee) && left.none?(Attendee)

      give_up_and_tell(now, by:, reason:)
    end
  end

  def end_with_activity = give_up(pieces, by: activity.cancelled_by)

  # What the hold calls when its time has passed. While somebody may still be paying, the places stay taken until
  # Stripe has ended that.
  def time_is_up
    change { end_payments || release }
  end

  def over? = state.in?(OVER)
  def holding? = held? && !hold.over?
  # Why it can no longer be confirmed or paid, or nil. Who accepted an offer can do so again while it is open.
  def late = holding? ? ended : :too_late

  # The people and the products that were not taken out.
  def pieces = [*attendees, *products].reject(&:cancelled_at)
  def total = pieces.sum(&:amount)
  def free? = total.zero?
  def charged? = held? || confirmed?

  # Before the person confirms for the first time. An offer that was accepted is no longer that.
  def in_the_form? = held? && offer_ends_at.nil?

  # Until the places are taken it costs what the activity asks today: nil when it no longer offers all of it.
  def price_now
    pieces.sum { cost_of it } if charged? || on_offer?
  end

  def on_offer?
    products, people = pieces.partition { it.is_a? Product }
    people.all? { it.category.in? activity.bands_on_offer } && products.all? { it.rate.in? activity.rates.select(&:product?) }
  end

  def cost_of(piece) = charged? ? piece.amount : piece.price

  # Whoever signs up when the date has passed has until the activity begins, and for one that has begun, until it
  # ends.
  def pay_by = [activity.pay_ends_at, activity.starts_at].find { it.after?(confirmed_at || Time.current) } || activity.ends_at

  # The person was deleted, or it is long ago. How many came and what they paid stays, and nobody waits any more: the
  # activity can get another date.
  def forget_person
    transaction do
      give_up pieces, by: nil unless confirmed? || over?
      remember_payer
      update_columns contact_id: nil, name: nil, phone: nil, email_address: nil, browser: nil
      attendees.forget
      refund_requests.update_all reason: nil, answer: nil
      forget_words_of_payments
    end
  end

  private

  def release
    offer_open? ? offer_until_its_end : update!(state: "lapsed")
  end

  def confirm_with(way_to_pay, payment: nil)
    update!(state: "confirmed", confirmed_at: Time.current, way_to_pay:)
    hold&.destroy!
    keep_photo_refusals
    messages.create!(kind: "confirmation", payment:)
  end

  # One that was never saved holds nothing to give up. What was paid for an activity that is cancelled goes back to all
  # of them together.
  def given_up? = new_record? || over? || (confirmed? && activity.cancelled?)

  def change
    transaction do
      persisted? ? lock! : activity.lock!
      errors.clear
      next false unless yield

      activity.follow_bookings
      # A place that became free meanwhile can have been offered to this very booking.
      reload
      true
    end
  end

  def answered_change
    change do
      # The board can have put a price since the last try.
      @_questions = nil
      next refuse(:changed_meanwhile) unless new_record?
      next refuse(:closed) unless Booking.open_for?(activity)

      self.test_data ||= Part.trying?
      next false unless valid?(:answers)
      next refuse(:not_on_offer) unless on_offer?
      next refuse(:child_signed_up) if child_signed_up?(without: begun_before)
      next refuse(:too_many) unless Activity::Capacity.whole(activity).fits?(self)

      # The board can stop asking something while the form is open, or ask something else before the person confirms.
      self.phone = nil unless activity.asks? :phone
      attendees.each(&:keep_what_is_asked)
      yield
    end
  end

  # The form sets the contact only of somebody who is signed in.
  def keep_contact
    self.agreed_to_mail = price_now.positive?
    signed_in = contact.present?
    self.contact ||= Contact.of_visitor(email_address, name:, phone:, language:, test_data: activity.test_data)
    Consent.give contact, questions, answer: consent, form: "sign_up", proven: signed_in
  end

  # Whoever has the link can have typed the address of somebody else.
  def agree_to_mail(answer)
    return true unless (question = mail_question)

    Consent.give(contact, [question], answer:, form: "sign_up", proven: false) && update!(agreed_to_mail: true)
  end

  # What each one costs today is what it costs for good.
  def charge
    pieces.each do |piece|
      piece.amount = piece.price
      piece.save! if piece.persisted?
    end
  end

  def keep_places_until(time)
    hold&.destroy!
    create_hold! ends_at: time, due_at: time
  end

  # Whoever leaves the form before the end never got a mail about it.
  def give_up_and_tell(gone, by:, reason:)
    in_the_form = in_the_form?
    give_up(gone, by:)
    returned = return_money_for(gone, reason:)
    unless in_the_form
      messages.create! kind: cancelled? ? "cancellation" : "change",
        refund: (returned if returned.is_a?(Refund)), refund_request: (returned if returned.is_a?(RefundRequest))
    end
    true
  end

  def give_up(gone, by:)
    gone.each { it.update! cancelled_at: Time.current }
    return true if pieces.any?

    end_payments
    hold&.destroy!
    update! state: "cancelled", cancelled_at: Time.current, cancelled_by: by
  end

  def keep_photo_refusals
    # A saved child has its own answer, which the family can change. A member can leave out the name of somebody.
    attendees.select { !it.cancelled_at && !it.child_id && it.photos_allowed == false && it.name }.each do
      refusal = PhotoRefusal.new(contact:, email_address:, name: it.name, source: "sign_up", test_data:)
      refusal.save! unless refusal.repeated?
    end
  end
end
