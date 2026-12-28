# Money of a payment that goes back. Stripe gives back what it took: it is asked whether it has made this refund before
# it is asked for it, however late the next try is. What came by hand, or what Stripe can no longer give back, waits
# for a member among the reimbursements.
#
# The payable defines refunded(refund), for when the money is on its way, and refund_by_hand(refund), for when the
# person has to say how they want it.
class Refund < ApplicationRecord
  include Claimable
  include Reimbursable
  include Sensitive

  # What was paid for something that nobody got.
  NOT_ACCEPTED = %w[places_full not_expected]
  BY_MEMBER = %w[faulty double mistake other]
  LONGEST_NOTE = 1000
  # Stripe has no money of ours to give back now. It can have some later.
  NO_MONEY = %w[balance_insufficient insufficient_funds]
  # Somebody gave it back in Stripe's own pages, or the bank of the person has claimed it. Another way would pay twice.
  PAID_ALREADY = %w[charge_already_refunded charge_disputed refund_disputed_payment charge_for_pending_refund_disputed merchant_request]

  # Only members read these.
  def self.refusal(reason) = ->(*) { I18n.t(reason, scope: "gestio.refunds.refusals", locale: :ca) }

  belongs_to :payment, inverse_of: :refunds
  belongs_to :decided_by, class_name: "Member", optional: true

  encrypts :note

  enum :reason, [*NOT_ACCEPTED, "cancelled", "requested", "activity_cancelled", *BY_MEMBER].index_by(&:itself), prefix: :because

  normalizes :note, with: -> { it.strip.presence }

  validates :amount, numericality: {only_integer: true, greater_than: 0}
  validates :reason, presence: true
  validates :note, presence: true, if: -> { reason.in? BY_MEMBER }
  validates :note, length: {maximum: LONGEST_NOTE}
  validate -> { errors.add :amount, :less_than_or_equal_to, count: payment.amount if payment.refunds.excluding(self).sum(&:amount) + amount.to_i > payment.amount }, on: :create

  validate -> { errors.add :base, :nobody_to_pay, message: self.class.refusal(:nobody_to_pay) if by_hand? && owed_to.nil? }, on: :create

  before_validation -> { assign_attributes by_hand: true, state: "done" }, on: :create, if: -> { payment.by_hand? }
  after_create_commit :carry_out_later, if: :pending?
  after_create -> { payment.payable.refund_by_hand self }, if: :by_hand?

  # What Reimbursement asks.
  def owed = by_hand? ? amount : 0
  def owed_to = payment.payable.contact

  # A member sent it, or took that back.
  def money_sent(on:)
    update! refunded_at: on
    payment.payable.refunded self
  end

  # Undone among the reimbursements: it is not sent after all.
  def wait_again
    self.refunded_at = nil
    super
  end

  # What Stripe tells later. It can say that a refund failed weeks after it said that it was done.
  def heard_from_stripe(status, reason)
    with_lock do
      if status.in?(%w[failed canceled]) then by_hand? || done_another_way(reason)
      elsif pending? then update! attempts: 0, due_at: Time.current
      end
    end
    carry_out_later if pending?
  end

  private

  def work_and_finish
    answer = StripeGateway.current(part: nil).refund(self)
    update! stripe_id: answer.id
    case answer.status
    when "succeeded" then finish_and_tell
    when "pending" then wait_for answer.reason
    else end_another_way answer.reason
    end
  rescue StripeGateway::Rejected => error
    NO_MONEY.include?(error.code) ? wait_for(error.code) : end_another_way(error.code)
  end

  def finish_and_tell
    transaction do
      finish! refunded_at: Time.current
      payment.payable.refunded self
    end
  end

  def end_another_way(reason)
    raise failure(reason) if owed_to.nil? || PAID_ALREADY.include?(reason)

    transaction do
      finish!
      go_by_hand
    end
  end

  def done_another_way(reason)
    return go_by_hand unless owed_to.nil? || PAID_ALREADY.include?(reason)

    update! state: "failed", refunded_at: nil
    Incident.leave failure(reason), key: incident_key, kind: incident_kind, record: self
  end

  def go_by_hand
    update! by_hand: true, state: "done", refunded_at: nil
    Incident.solve key: incident_key
    payment.payable.refund_by_hand self
  end

  def failure(reason) = ApplicationGateway::Refused.because(:refund_failed, reason:)

  # Until there is money in the account, for one, which can take days. The board hears of it, and Stripe is asked again
  # each day.
  def wait_for(reason)
    waiting = ApplicationGateway::Unavailable.because(:refund_waiting, reason:)
    raise waiting if attempts < ATTEMPTS

    transaction do
      settle state: "pending", attempts: 0, due_at: 1.day.from_now
      Incident.leave waiting, key: incident_key, kind: incident_kind, record: self
    end
  end
end
