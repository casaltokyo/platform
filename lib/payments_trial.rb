# Asks Stripe itself, with the test keys: a payment that goes through and is given back, one that is ended, and one
# that Stripe refuses. No money moves, and nothing is written in the database.
class PaymentsTrial
  Row = Struct.new(:id, :amount, :accepts, :stripe_id, :payment)

  def self.run(...) = new(...).run

  def initialize(output: $stdout)
    @output = output
  end

  def run
    paid = step("Begin a payment by card") { begin_payment }
    step("The same request again gives the same payment") { gateway.start(paid).id == paid.stripe_id or raise "Stripe made another one." }
    step("Pay it with the test card of Stripe") { gateway.pay_with_test_card paid.stripe_id }
    step("Ending it says that it was paid") { gateway.cancel(paid.stripe_id).status == "succeeded" or raise "Stripe says something else." }
    step("Read the fee") { gateway.details(paid.stripe_id).then { @output.puts "  #{it.way}, #{it.fee || "not counted yet"}" } }
    refund = Row.new(id: StripeWebhook::TRIAL + SecureRandom.uuid, amount: paid.amount, payment: paid)
    step("Stripe has its money") { gateway.holds_money_of?(refund) or raise "Stripe says something else." }
    first = step("Give it back") { gateway.refund(refund) }
    step("Asked again, it is not given back twice") { gateway.refund(refund).id == first.id or raise "Stripe made another one." }
    step("And its money is gone") { gateway.holds_money_of?(refund) and raise "Stripe says something else." }
    step("Read what can go back now") { @output.puts "  #{gateway.available}" }
    step("End a payment that nobody paid") { gateway.cancel(begin_payment.stripe_id).status == "canceled" or raise "Stripe says something else." }
    step("A payment that is too small is refused") { refused? { begin_payment(amount: 1) } or raise "Stripe accepted it." }
    step("Begin a payment that PayPay can take too") { begin_payment(accepts: %w[card paypay]) } if Part.on?(:paypay)
    @output.puts "All of it worked."
  end

  private

  def gateway = StripeGateway.current(part: nil)

  def step(name)
    @output.puts name
    yield
  end

  def begin_payment(amount: 500, accepts: %w[card])
    Row.new(id: StripeWebhook::TRIAL + SecureRandom.uuid, amount:, accepts:).tap { it.stripe_id = gateway.start(it).id }
  end

  def refused?
    yield
    false
  rescue StripeGateway::Rejected
    true
  end
end
