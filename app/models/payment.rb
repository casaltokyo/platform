# Money that somebody pays online. A row is one payment of Stripe for a card, Apple Pay, Google Pay and PayPay
# alike, so whatever the person tries, it can succeed only once. status says how it is:
#
#   starting   saved before Stripe is asked, so that a payment whose answer was lost is not forgotten
#   open       the person can pay
#   succeeded  only Stripe says so, never the browser
#   cancelled  Stripe takes no more money for it
#
# Its work is to end it at Stripe: from due_at on nobody should pay any more. What it is for, the payable, keeps
# what it holds until then. The payable defines paid(payment) and payment_cancelled(payment).
class Payment < ApplicationRecord
  include Claimable
  include Sensitive

  WALLETS = %w[apple_pay google_pay]
  # Each kind that Stripe knows, with its part, how it can be paid and what it takes, in yen.
  KINDS = {
    "card" => {part: :card_payments, ways: ["card", *WALLETS], amounts: 50..99_999_999},
    "paypay" => {part: :paypay, ways: %w[paypay], amounts: 50..1_000_000}
  }
  UNDER_WAY = %w[starting open]
  WAYS = KINDS.values.flat_map { it[:ways] }
  # Whoever tries cards that are not theirs needs many tries.
  MOST_REFUSED_CARDS = 5

  belongs_to :payable, polymorphic: true
  has_one :fee, class_name: "Payment::Fee", dependent: :destroy, inverse_of: :payment
  has_many :refunds, dependent: :restrict_with_exception
  has_many :board_notices, as: :subject, dependent: :delete_all

  enum :status, %w[starting open succeeded cancelled].index_by(&:itself), default: "starting", prefix: :money

  validates :amount, numericality: {only_integer: true, greater_than: 0}
  validates :way, inclusion: WAYS, allow_nil: true

  scope :under_way, -> { where(status: UNDER_WAY) }

  after_update_commit :carry_out_later, if: -> { pending? && saved_change_to_due_at? && !due_at.future? }

  class << self
    def kinds_for(amount) = kinds_on.select { KINDS[it][:amounts].cover? amount }
    def kinds_on = KINDS.keys.select { Part.on? KINDS[it][:part] }
  end

  def under_way? = status.in?(UNDER_WAY)
  # Stripe is being asked to end it, or was asked and did not answer.
  def ending? = !pending? || !due_at.future?
  # The board can switch one off while somebody pays.
  def ways = (accepts & self.class.kinds_on).flat_map { KINDS[it][:ways] }
  def too_many_cards? = refused_cards >= MOST_REFUSED_CARDS
  def refunded = refunds.sum(&:amount)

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

  def return_money(reason) = refunds.create!(amount: amount - refunded, reason:, test_data:)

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
