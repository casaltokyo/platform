# Money of a payment that goes back the way it came. Stripe is asked whether it has made this refund before it is
# asked for it, however late the next try is.
class Refund < ApplicationRecord
  include Claimable
  include Sensitive

  belongs_to :payment, inverse_of: :refunds

  enum :reason, %w[places_full not_expected].index_by(&:itself), prefix: :because

  validates :amount, numericality: {only_integer: true, greater_than: 0}
  validate -> { errors.add :amount, :less_than_or_equal_to, count: payment.amount if payment.refunds.excluding(self).sum(&:amount) + amount > payment.amount }, on: :create

  private

  def work_and_finish
    answer = StripeGateway.current(part: nil).refund(self)
    update! stripe_id: answer.id
    case answer.status
    when "succeeded" then finish! refunded_at: Time.current
    when "pending" then wait_for answer
    else raise ApplicationGateway::Refused.because(:refund_failed, reason: answer.reason)
    end
  end

  # Until there is money in the account, for one, which can take days. The board hears of it, and Stripe is asked again
  # each day.
  def wait_for(answer)
    waiting = ApplicationGateway::Unavailable.because(:refund_waiting, reason: answer.reason)
    raise waiting if attempts < ATTEMPTS

    transaction do
      settle state: "pending", attempts: 0, due_at: 1.day.from_now
      Incident.leave waiting, key: incident_key, kind: incident_kind, record: self
    end
  end
end
