# Money that somebody pays. Online, a row is one payment of Stripe for a card, Apple Pay, Google Pay and PayPay
# alike, so whatever the person tries, it can succeed only once. status says how it is:
#
#   starting   saved before Stripe is asked, so that a payment whose answer was lost is not forgotten
#   open       the person can pay
#   succeeded  only Stripe says so, never the browser
#   cancelled  Stripe takes no more money for it
#
# Its work is to end it at Stripe: from due_at on nobody should pay any more. What it is for, the payable, keeps
# what it holds until then. The payable includes Payable, and defines paid(payment) and payment_cancelled(payment).
#
# Money in cash or by transfer has a row when a member says that it came. It is succeeded from the beginning, and
# cancelled when that was a mistake.
class Payment < ApplicationRecord
  include Claimable
  include Importable
  include Sensitive

  WALLETS = %w[apple_pay google_pay]
  # Each kind that Stripe knows, with its part, how it can be paid and what it takes, in yen.
  KINDS = {
    "card" => {part: :card_payments, ways: ["card", *WALLETS], amounts: 50..99_999_999},
    "paypay" => {part: :paypay, ways: %w[paypay], amounts: 50..1_000_000}
  }
  LEAST_ONLINE = KINDS.values.map { it[:amounts].min }.min
  # A card at an event is charged with Square, and a member types it in.
  SQUARE = "square"
  # The site before this one charged cards through the same account of Square.
  OLD_SITE = "old_site"
  AT_SQUARE = [SQUARE, OLD_SITE]
  BY_HAND = [*Activity::Places::WAYS_TO_PAY_LATER, SQUARE]
  UNDER_WAY = %w[starting open]
  WAYS = KINDS.values.flat_map { it[:ways] }
  # Whoever tries cards that are not theirs needs many tries.
  MOST_REFUSED_CARDS = 5

  belongs_to :payable, polymorphic: true
  belongs_to :received_by, class_name: "Member", optional: true
  has_one :fee, class_name: "Payment::Fee", dependent: :destroy, inverse_of: :payment
  has_many :refunds, dependent: :restrict_with_exception
  has_many :refund_requests, dependent: :destroy
  has_many :booking_messages, class_name: "Booking::Message", dependent: :destroy
  has_many :lesson_pack_messages, class_name: "LessonPack::Message", dependent: :destroy
  has_many :board_notices, as: :subject, dependent: :delete_all

  # What the person got when it was paid. It is never made again: the activity can change later.
  has_one_attached :order_details

  encrypts :person, :email_address

  enum :status, %w[starting open succeeded cancelled].index_by(&:itself), default: "starting", prefix: :money

  validates :amount, numericality: {only_integer: true, greater_than: 0}
  validates :way, inclusion: [*WAYS, *BY_HAND, OLD_SITE], allow_nil: true
  with_options if: :by_hand? do
    # The old site does not say which member took it.
    validates :received_by, presence: true, on: :create, unless: -> { EdgeTags.importing }
    validates :received_at, presence: true, comparison: {less_than: -> { Time.current.end_of_day }, message: Expense.refusal(:in_the_future), allow_nil: true}
  end

  scope :under_way, -> { where(status: UNDER_WAY) }

  after_update_commit :carry_out_later, if: -> { pending? && saved_change_to_due_at? && !due_at.future? }

  class << self
    # Those of a year that nobody has to account for any more.
    def forget_old
      where.not(status: UNDER_WAY).where.not(id: Refund.unsettled.with_payment.select(:payment_id))
        .where("COALESCE(payments.received_at, payments.created_at) < ?", CasalYear.kept_from.beginning_of_day).find_each.count(&:forget)
    end

    def kinds_for(amount) = kinds_on.select { KINDS[it][:amounts].cover? amount }
    def kinds_on = KINDS.keys.select { Part.on? KINDS[it][:part] }
  end

  # Who paid, for the board, also when that person is not here any more.
  def payer = payable.label || [person, email_address].compact.join(" · ").presence

  # Kept from when nothing else says it, so that the accounts still do.
  def remember_payer(name:, email_address:)
    update_columns person: name, email_address:
  end

  # A refund of a later year stays for its own time. What was paid would look unpaid without its last payment.
  def forget
    with_lock do
      # One can have begun since the list was read.
      next if refunds.unsettled.any? || refund_requests.waiting.any? || payable.owed_after_cancelling?

      refunds.each(&:outlive_payment)
      refunds.reset
      destroy!
      payable.destroy! if payable.reload.payments.none?
      true
    end
  end

  def by_hand? = way.in?(BY_HAND)
  def at_square? = way.in?(AT_SQUARE)
  # The person hears of it, so it has to be about something that writes to them.
  def can_give_back? = left.positive? && payable.is_a?(Payable)
  def under_way? = status.in?(UNDER_WAY)
  # Stripe is being asked to end it, or was asked and did not answer.
  def ending? = !pending? || !due_at.future?
  # The board can switch one off while somebody pays.
  def ways = (accepts & self.class.kinds_on).flat_map { KINDS[it][:ways] }
  def too_many_cards? = refused_cards >= MOST_REFUSED_CARDS
  def refunded = refunds.select(&:persisted?).sum(&:amount)
  # Nothing of a receipt that was undone.
  def left = money_succeeded? ? amount - refunded : 0
  def goes_back_by_hand? = by_hand? && !at_square?
  # Nobody knows who to give cash back to once that person was deleted.
  def can_go_back = (goes_back_by_hand? && payable.contact.nil?) ? 0 : left
  def not_accepted? = refunds.any? { it.reason.in? Refund::NOT_ACCEPTED }

  # Called while the person waits. The answer lets their browser pay this and nothing else. When it was lost, or
  # the person tries again, Stripe gives the same payment.
  def start
    intent = StripeGateway.current(part: KINDS.values.find { it[:ways].include? way }[:part]).start(self)
    with_lock { update! stripe_id: intent.id, status: "open" if money_starting? }
    raise ApplicationGateway::Unavailable.because(:payment_over) if money_cancelled?

    intent.client_secret
  rescue StripeGateway::Rejected
    with_lock { cancelled! if money_starting? }
    raise
  end

  def end_now
    update! state: "pending", attempts: 0, due_at: Time.current if under_way? && (failed? || !ending?)
  end

  # The same news twice, or from two sides, counts once.
  def succeed(received_at:, stripe_id:)
    with_lock do
      next if money_succeeded?

      update!(status: "succeeded", state: "done", received_at:, stripe_id:)
      Incident.solve key: incident_key
      create_fee!(test_data:)
      payable.paid self
    end
  end

  def refuse_card
    with_lock do
      increment! :refused_cards
      end_now if too_many_cards?
    end
  end

  # A member took one booking for another, or the wrong day. Who asked for that money gets an answer
  # first. What was going to be given back of it, and was not sent yet, had never come either.
  def undoable? = by_hand? && money_succeeded? && refunds.none?(&:refunded_at) && RefundRequest.waiting.where(payment: self).none?

  def undo_receipt
    with_lock do
      next false unless undoable?

      refunds.each do |refund|
        payable.refund_withdrawn refund
        refund.destroy!
      end
      update! status: "cancelled"
    end
  end

  def order_details_once(filename:)
    order_details.attach(io: StringIO.new(yield), filename:, content_type: "application/pdf") unless order_details.attached?
    order_details
  end

  def return_money(reason, amount: left, note: nil, by: nil) = refunds.create!(amount:, reason:, note:, decided_by: by, test_data:)

  # Nor did the old site write down what it was for.
  def returned_by_member? = refunds.any? { it.reason.in? [*Refund::BY_MEMBER, "old_site"] }

  # What a member decides by themselves. seen is what was left when they opened the form. The answer is a refund with
  # errors when it could not be done.
  def refund_by_member(by:, seen:, reason:, amount:, note:)
    with_lock do
      changed = seen.to_i != left
      refund = refunds.new(amount:, note:, reason: reason.presence_in(payable.reasons_to_return), decided_by: by, test_data:)
      changed ? refund.errors.add(:base, :changed_meanwhile, message: Refund.refusal(:changed_meanwhile)) : refund.save
      refund
    end
  end

  private

  def work_and_finish
    intent = StripeGateway.current(part: nil).cancel(stripe_id) if money_open?
    still_under_way unless intent.nil? || intent.status.in?(%w[canceled succeeded])

    transaction do
      finish!
      if intent&.status == "succeeded" then succeed(received_at: intent.received_at, stripe_id: intent.id)
      # Nobody can pay one that is still starting: what the browser needs for it leaves only once it is open.
      elsif intent || money_starting? then cancelled! if under_way?
      # Stripe answered the person after this work looked.
      elsif money_open? then still_under_way
      end
    end
  end

  def still_under_way = raise(ApplicationGateway::Unavailable.because(:payment_under_way))

  def cancelled!
    update! status: "cancelled", state: "done"
    payable.payment_cancelled self
  end
end
