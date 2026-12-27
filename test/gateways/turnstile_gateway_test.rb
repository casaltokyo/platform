require "test_helper"

class TurnstileGatewayTest < ActiveSupport::TestCase
  KEYS = {turnstile_secret_key: "secret", turnstile_site_key: "site"}

  test "Cloudflare says whether the answer is that of a person" do
    [true, false].each do |success|
      answers(success:, "error-codes": success ? [] : ["timeout-or-duplicate"])

      assert_equal success, ask("token")
      assert_requested(:post, TurnstileGateway::ADDRESS.to_s) { URI.decode_www_form(it.body).to_h == {"secret" => "secret", "response" => "token", "remoteip" => "192.0.2.1"} }
      WebMock.reset!
    end
  end

  test "no answer, or one that Cloudflare never gave, is not sent" do
    [nil, "", "x" * 2049].each { assert_not ask(it) }
  end

  test "a wrong key is told apart from what may work later" do
    answers success: false, "error-codes": ["invalid-input-secret"]
    assert_raises(ApplicationGateway::Refused) { ask "token" }

    answers success: false, "error-codes": ["internal-error"]
    assert_raises(ApplicationGateway::Unavailable) { ask "token" }

    stub_request(:post, TurnstileGateway::ADDRESS).to_timeout
    assert_raises(ApplicationGateway::Unavailable) { ask "token" }
  end

  private

  def ask(answer) = on_the_server(**KEYS) { TurnstileGateway.current(part: nil).person?(answer, address: "192.0.2.1") }
  def answers(**body) = stub_request(:post, TurnstileGateway::ADDRESS).to_return(body: body.to_json)
end
