require "test_helper"
require "rake"

class PaymentsTaskTest < ActiveSupport::TestCase
  API = "https://api.stripe.com/v1"
  KEYS = {stripe_publishable_key: "pk_test_x", stripe_secret_key: "sk_test_x", stripe_webhook_secret: "whsec_x"}

  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("payments:try")
    Part[:paypay].switch_off
  end

  teardown { Rails.configuration.x.site_hosts = [] }

  test "try pays, ends and gives back, and notices when Stripe makes a second payment of the same request" do
    stand_for_stripe
    assert_includes output_of("try"), "All of it worked."

    stand_for_stripe forgets: true
    assert_raises(RuntimeError) { output_of "try" }
    assert_not Rails.configuration.x.live_services
  end

  test "try asks nothing without keys, nor with the real ones" do
    [{}, {**KEYS, stripe_secret_key: "sk_live_x"}].each do |keys|
      with_keys(**keys) { capture_io { assert_raises(SystemExit) { Rake::Task["payments:try"].execute } } }
    end
    assert_not_requested :any, /stripe/
  end

  test "each address of the site is told to Stripe, and without keys the deploy goes on" do
    Rails.configuration.x.site_hosts = %w[prova.example.com example.com]
    assert_includes output_of("register_addresses"), "New: 2."
    assert_equal %w[prova.example.com example.com], Fake::StripeGateway.sent.pluck(:host)

    assert_includes on_the_server { capture_io { Rake::Task["payments:register_addresses"].execute } }.first, "Missing keys: stripe_publishable_key"
  end

  private

  def output_of(task) = with_keys(**KEYS) { capture_io { Rake::Task["payments:#{task}"].execute } }.first

  # As much of Stripe as the trial asks for.
  def stand_for_stripe(forgets: false)
    intents = {}
    keys = {}
    refunds = []
    answer = ->(body, status: 200) { {status:, body: body.to_json, headers: {"Content-Type" => "application/json"}} }
    error = ->(code) { answer.call({error: {type: "invalid_request_error", code:, message: code}}, status: 400) }

    stub_request(:post, "#{API}/payment_intents").to_return do |request|
      next error.call("amount_too_small") if request.body[/amount=(\d+)/, 1].to_i < 50

      key = forgets ? SecureRandom.hex : request.headers["Idempotency-Key"]
      id = keys[key] ||= "pi_#{keys.size}"
      answer.call(intents[id] ||= {id:, object: "payment_intent", status: "requires_payment_method", client_secret: "x"})
    end
    stub_request(:post, %r{payment_intents/pi_\d+/(confirm|cancel)}).to_return do |request|
      id, action = request.uri.path.split("/").last(2)
      next error.call("payment_intent_unexpected_state") if intents[id][:status] == "succeeded"

      answer.call(intents[id] = intents[id].merge(status: (action == "confirm") ? "succeeded" : "canceled"))
    end
    stub_request(:get, %r{payment_intents/pi_\d+}).to_return do |request|
      charge = {id: "ch_1", object: "charge", created: 1, amount: 500, amount_refunded: 500 * refunds.size, disputed: false, payment_method_details: {type: "card", card: {}}, balance_transaction: {id: "txn_1", object: "balance_transaction", fee: 18}}
      answer.call(intents[request.uri.path.split("/").last].merge(latest_charge: charge))
    end
    stub_request(:get, "#{API}/balance").to_return { answer.call({object: "balance", available: [{amount: 0, currency: "jpy"}], pending: []}) }
    stub_request(:get, /refunds/).to_return { answer.call({object: "list", data: refunds}) }
    stub_request(:post, "#{API}/refunds").to_return do |request|
      refunds << {id: "re_#{refunds.size}", object: "refund", status: "succeeded", metadata: {refund: CGI.unescape(request.body)[/metadata\[refund\]=([\w-]+)/, 1]}}
      answer.call(refunds.last)
    end
  end
end
