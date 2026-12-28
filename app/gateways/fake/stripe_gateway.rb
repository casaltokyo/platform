# Keeps its payments in memory, and forgets nothing: asked twice for the same, it gives the same. A test makes a
# payment go through with Fake::StripeGateway.pay(id).
class Fake::StripeGateway < StripeGateway
  include Fake::Recorder

  class << self
    # refuses_refunds is the code with which Stripe refuses each new one. claimed says that the bank has the money.
    attr_accessor :available, :claimed, :fee, :reason_of_refunds, :refuses_refunds, :status_of_refunds, :way
    attr_reader :lost
    # Its list of what happened. Until a test writes one it has what our rows say, because it forgets its own payments
    # when the server starts again.
    attr_writer :movements

    def movements = @movements || [*Payment.where.not(stripe_id: nil).money_succeeded.includes(:fee).map { of_payment it }, *Refund.where.not(stripe_id: nil).where.not(refunded_at: nil).map { of_refund it }]

    def intents = @_intents ||= {}
    def refunds = @_refunds ||= {}
    def domains = @_domains ||= []

    def pay(id) = intents[id] = intents.fetch(id).with(status: "succeeded", received_at: Time.current)

    # Stripe does what it is asked, and its answer never comes.
    def lose_answers(error = ApplicationGateway::Unavailable.new("Stripe: APIConnectionError"))
      @lost = error
    end

    def of_payment(payment, **)
      movement(kind: :payment, about: payment.stripe_id, amount: payment.amount, fee: payment.fee&.amount || fee, at: payment.received_at, **)
    end

    def of_refund(refund, **)
      movement(kind: :refund, about: refund.stripe_id, amount: -refund.amount, fee: 0, at: refund.refunded_at, **)
    end

    def movement(about:, **) = StripeGateway::Movement.new(id: "txn_#{about}", about:, undone: false, **)

    def reset
      super
      @movements = @_intents = @_refunds = @_domains = @lost = @way = @reason_of_refunds = @refuses_refunds = @claimed = nil
      @status_of_refunds = "succeeded"
      @fee = 108
      @available = 1_000_000
    end
  end

  def start(payment)
    record :start, payment: payment.id, amount: payment.amount, accepts: payment.accepts
    id = "pi_#{payment.id.delete("-")}"
    answer self.class.intents[id] ||= Intent.new(id:, status: "requires_payment_method", client_secret: "#{id}_secret", received_at: nil)
  end

  def cancel(id)
    record(:cancel, id:)
    # One from before the server started again.
    intent = self.class.intents[id] || Intent.new(id:, status: "requires_payment_method", client_secret: nil, received_at: nil)
    self.class.intents[id] = intent = intent.with(status: "canceled") if intent.status.start_with? "requires_"
    answer intent
  end

  def details(id)
    record(:details, id:)
    Details.new(way: self.class.way || "card", fee: self.class.fee)
  end

  def refund(refund)
    record :refund, refund: refund.id, amount: refund.amount
    raise Rejected.new("Stripe: InvalidRequestError 400").tap { it.code = self.class.refuses_refunds } if self.class.refuses_refunds

    answer self.class.refunds[refund.id] ||= Answer.new(id: "re_#{refund.id.delete("-")}", status: self.class.status_of_refunds, reason: self.class.reason_of_refunds)
  end

  def holds_money_of?(refund)
    record :holds_money_of, refund: refund.id
    !self.class.claimed
  end

  def available
    record :available
    self.class.available
  end

  def movements(from, to)
    record(:movements, from:, to:)
    self.class.movements.select { it.at.between? from, to }.sort_by(&:at).reverse
  end

  def register(host)
    record(:register, host:)
    self.class.domains.exclude?(host) && self.class.domains << host && true
  end

  private

  def answer(answer)
    raise self.class.lost if self.class.lost

    answer
  end
end
