require "test_helper"

class StripeGatewayTest < ActiveSupport::TestCase
  API = "https://api.stripe.com/v1"
  KEYS = {stripe_publishable_key: "pk_test_x", stripe_secret_key: "sk_test_x", stripe_webhook_secret: "whsec_x"}
  PAYMENT = Payment.new(id: "01900000-0000-7000-8000-000000000001", amount: 3000, accepts: %w[card paypay], stripe_id: "pi_1")
  REFUND = Refund.new(id: "01900000-0000-7000-8000-000000000002", amount: 1000, payment: PAYMENT)

  test "a payment begins with its amount, its kinds and the number of our row, under a key of its own" do
    request = stub_request(:post, "#{API}/payment_intents")
      .with(headers: {"Authorization" => "Bearer sk_test_x", "Idempotency-Key" => "payment/#{PAYMENT.id}"},
        body: {"amount" => "3000", "currency" => "jpy", "allowed_payment_method_types" => %w[card paypay], "metadata" => {"payment" => PAYMENT.id}})
      .to_return_json(body: intent("requires_payment_method", client_secret: "pi_1_secret"))

    answer = on_stripe { it.start PAYMENT }
    assert_equal ["pi_1", "requires_payment_method", "pi_1_secret"], [answer.id, answer.status, answer.client_secret]
    assert_requested request, times: 1
  end

  test "what cannot be ended is read as it is" do
    stub_request(:post, "#{API}/payment_intents/pi_1/cancel").to_return_json(body: intent("canceled"))
    assert_equal "canceled", on_stripe { it.cancel "pi_1" }.status

    stub_request(:post, "#{API}/payment_intents/pi_1/cancel").to_return_json(status: 400, body: {error: {type: "invalid_request_error", code: "payment_intent_unexpected_state", message: "x"}})
    stub_request(:get, "#{API}/payment_intents/pi_1").with(query: hash_including({})).to_return_json(body: intent("succeeded", latest_charge: {id: "ch_1", object: "charge", created: 1_800_000_000}))
    answer = on_stripe { it.cancel "pi_1" }
    assert_equal ["succeeded", Time.zone.at(1_800_000_000)], [answer.status, answer.received_at]

    stub_request(:post, "#{API}/payment_intents/pi_1/cancel").to_return_json(status: 404, body: {error: {type: "invalid_request_error", code: "resource_missing", message: "x"}})
    assert_raises(StripeGateway::Rejected) { on_stripe { it.cancel "pi_1" } }
  end

  test "how it was paid, and the fee once it is counted" do
    {
      {type: "card", card: {wallet: nil}} => "card",
      {type: "card", card: {wallet: {type: "apple_pay"}}} => "apple_pay",
      {type: "card", card: {wallet: {type: "link"}}} => "card",
      {type: "paypay", paypay: {}} => "paypay"
    }.each do |payment_method_details, way|
      charge = {id: "ch_1", object: "charge", payment_method_details:, balance_transaction: {id: "txn_1", object: "balance_transaction", fee: 108}}
      stub_request(:get, "#{API}/payment_intents/pi_1").with(query: {expand: ["latest_charge.balance_transaction"]}).to_return_json(body: intent("succeeded", latest_charge: charge))
      assert_equal [way, 108], on_stripe { it.details "pi_1" }.then { [it.way, it.fee] }
    end

    charge = {id: "ch_1", object: "charge", payment_method_details: {type: "paypay"}, balance_transaction: nil}
    stub_request(:get, "#{API}/payment_intents/pi_1").with(query: hash_including({})).to_return_json(body: intent("succeeded", latest_charge: charge))
    assert_nil on_stripe { it.details "pi_1" }.fee
  end

  test "a refund is looked for before it is made" do
    list = stub_request(:get, "#{API}/refunds").with(query: {payment_intent: "pi_1", limit: 100}).to_return_json(body: {object: "list", data: [refund("re_0", "other")]})
    create = stub_request(:post, "#{API}/refunds")
      .with(headers: {"Idempotency-Key" => "refund/#{REFUND.id}"}, body: {"payment_intent" => "pi_1", "amount" => "1000", "metadata" => {"refund" => REFUND.id}})
      .to_return_json(body: refund("re_1", REFUND.id, status: "pending", pending_reason: "insufficient_funds"))
    assert_equal ["re_1", "pending", "insufficient_funds"], on_stripe { it.refund REFUND }.then { [it.id, it.status, it.reason] }

    remove_request_stub list
    stub_request(:get, "#{API}/refunds").with(query: hash_including({})).to_return_json(body: {object: "list", data: [refund("re_1", REFUND.id)]})
    assert_equal ["re_1", "succeeded"], on_stripe { it.refund REFUND }.then { [it.id, it.status] }
    assert_requested create, times: 1
  end

  test "Stripe has the money of a refund unless it went back or the bank has claimed it" do
    {{amount_refunded: 0, disputed: false} => true, {amount_refunded: 2000, disputed: false} => true, {amount_refunded: 2001, disputed: false} => false, {amount_refunded: 0, disputed: true} => false}.each do |charge, has|
      stub_request(:get, "#{API}/payment_intents/pi_1").with(query: {expand: ["latest_charge"]}).to_return_json(body: intent("succeeded", latest_charge: {id: "ch_1", object: "charge", amount: 3000, **charge}))
      assert_equal has, on_stripe { it.holds_money_of? REFUND }, charge.to_s
    end
  end

  test "what can go back now is in yen" do
    stub_request(:get, "#{API}/balance").to_return_json(body: {object: "balance", available: [{amount: 4_000, currency: "jpy"}, {amount: 99, currency: "eur"}], pending: [{amount: 7_000, currency: "jpy"}]})
    assert_equal 4_000, on_stripe(&:available)
  end

  test "another try helps after a cut, a failure of Stripe or too many requests, and not after a refusal" do
    {500 => "api_error", 429 => "invalid_request_error", 409 => "idempotency_error"}.each do |status, type|
      failing(status:, type:)
      assert_raises(ApplicationGateway::Unavailable, status.to_s) { on_stripe { it.start PAYMENT } }
    end
    stub_request(:post, "#{API}/payment_intents").to_timeout
    assert_raises(ApplicationGateway::Unavailable) { on_stripe { it.start PAYMENT } }
    assert_requested :post, "#{API}/payment_intents", times: 4

    {401 => "invalid_request_error", 403 => "invalid_request_error"}.each do |status, type|
      failing(status:, type:)
      error = assert_raises(ApplicationGateway::Refused, status.to_s) { on_stripe { it.start PAYMENT } }
      assert_not_kind_of StripeGateway::Rejected, error
    end
    failing(status: 400, type: "invalid_request_error", code: "amount_too_small")
    error = assert_raises(StripeGateway::Rejected) { on_stripe { it.start PAYMENT } }
    assert_equal "Stripe: InvalidRequestError 400 amount_too_small", error.message
    failing(status: 400, type: "idempotency_error")
    assert_not_kind_of StripeGateway::Rejected, assert_raises(ApplicationGateway::Refused) { on_stripe { it.start PAYMENT } }
  end

  test "an address is told to Stripe once" do
    known = stub_request(:get, "#{API}/payment_method_domains").with(query: {domain_name: "example.com", enabled: true}).to_return_json(body: {object: "list", data: []})
    create = stub_request(:post, "#{API}/payment_method_domains").with(body: {"domain_name" => "example.com"}).to_return_json(body: {id: "pmd_1", object: "payment_method_domain"})
    assert on_stripe { it.register "example.com" }

    remove_request_stub known
    stub_request(:get, "#{API}/payment_method_domains").with(query: hash_including({})).to_return_json(body: {object: "list", data: [{id: "pmd_1", object: "payment_method_domain"}]})
    assert_not on_stripe { it.register "example.com" }
    assert_requested create, times: 1
  end

  test "real money is paid at the public address, and invented money at the one for trying" do
    Rails.configuration.x.site_hosts = %w[prova.example.com example.com]
    on_the_server(**KEYS) { assert_equal [true, "prova.example.com"], [StripeGateway.test?, StripeGateway.host] }
    on_the_server(**KEYS, stripe_secret_key: "sk_live_x") { assert_equal [false, "example.com"], [StripeGateway.test?, StripeGateway.host] }
    assert_nil StripeGateway.host
  ensure
    Rails.configuration.x.site_hosts = []
  end

  test "what moved comes page after page, and each line says what it is about" do
    pages = [[line("txn_9", "payout", -5_000), line("txn_8", "refund_failure", 500, source: refund("re_2", "x", status: "failed")), line("txn_7", "adjustment", -3_000, fee: 1_500, source: {id: "dp_1", object: "dispute"}), line("txn_6b", "charge", 700, source: {id: "ch_9", object: "charge", payment_intent: nil}), line("txn_6", "stripe_fee", -200)],
      [line("txn_5", "payment_refund", -1_000, source: refund("re_1", "x")), line("txn_4", "payment", 2_000, fee: 72, source: {id: "py_1", object: "charge", payment_intent: "pi_2"}), line("txn_3", "charge", 3_000, fee: 108, source: {id: "ch_1", object: "charge", payment_intent: "pi_1"})]]
    asked = {created: {gte: 100, lte: 200}, limit: 100, expand: ["data.source"]}
    stub_request(:get, "#{API}/balance_transactions").with(query: asked).to_return_json(body: list(pages.first, has_more: true))
    stub_request(:get, "#{API}/balance_transactions").with(query: {**asked, starting_after: "txn_6"}).to_return_json(body: list(pages.second))

    movements = on_stripe { it.movements Time.zone.at(100), Time.zone.at(200) }
    assert_equal [[:refund, "re_2", 500, 0, true], [:other, nil, -3_000, 1_500, false], [:payment, "ch_9", 700, 0, false], [:other, nil, -200, 0, false], [:refund, "re_1", -1_000, 0, false], [:payment, "pi_2", 2_000, 72, false], [:payment, "pi_1", 3_000, 108, false]],
      movements.map { [it.kind, it.about, it.amount, it.fee, it.undone] }
    assert_equal ["txn_8", Time.zone.at(150)], movements.first.then { [it.id, it.at] }
  end

  private

  def line(id, type, amount, fee: 0, source: nil) = {id:, object: "balance_transaction", type:, amount:, fee:, net: amount - fee, currency: "jpy", created: 150, source:}
  def list(data, has_more: false) = {object: "list", url: "/v1/balance_transactions", has_more:, data:}

  def on_stripe(&) = on_the_server(**KEYS) { yield StripeGateway.current(part: nil) }
  def intent(status, **) = {id: "pi_1", object: "payment_intent", status:, **}
  def refund(id, row, status: "succeeded", **) = {id:, object: "refund", status:, metadata: {refund: row}, **}

  def failing(status:, **error)
    stub_request(:post, "#{API}/payment_intents").to_return_json(status:, body: {error: {message: "Quotes nora@example.com", **error}})
  end
end
