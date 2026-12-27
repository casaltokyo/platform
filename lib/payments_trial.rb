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
    step("Pay it with the test card of Stripe") { pay paid }
    step("Ending it says that it was paid") { gateway.cancel(paid.stripe_id).status == "succeeded" or raise "Stripe says something else." }
    step("Read the fee") { gateway.details(paid.stripe_id).then { @output.puts "  #{it.way}, #{it.fee || "not counted yet"}" } }
    refund = Row.new(id: SecureRandom.uuid, amount: paid.amount, payment: paid)
    first = step("Give it back") { gateway.refund(refund) }
    step("Asked again, it is not given back twice") { gateway.refund(refund).id == first.id or raise "Stripe made another one." }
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
    Row.new(id: SecureRandom.uuid, amount:, accepts:).tap { it.stripe_id = gateway.start(it).id }
  end

  def pay(row)
    Stripe::StripeClient.new(ServiceKeys[:stripe_secret_key]).v1.payment_intents.confirm(row.stripe_id, {payment_method: "pm_card_visa", return_url: "https://example.com"})
  end

  def refused?
    yield
    false
  rescue StripeGateway::Rejected
    true
  end
end
