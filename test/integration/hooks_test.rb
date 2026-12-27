require "test_helper"
require "support/sample_webhook"

class HooksTest < ActionDispatch::IntegrationTest
  class PasswordController < Hooks::BaseController
    private

    def authentic? = password?(:sample_password)
    def outside_id = params.require(:id)
  end

  class StripeStyleController < PasswordController
    private

    def authentic? = stripe_signature?(:sample_secret)
  end

  class DiscordStyleController < PasswordController
    private

    def authentic? = discord_signature?(:sample_public_key)
  end

  BODY = {id: "message-1", text: "Què fas, 日本?"}.to_json
  KEY = OpenSSL::PKey.generate_key("ED25519")
  KEYS = {sample_password: "secret", sample_secret: "whsec", sample_public_key: KEY.raw_public_key.unpack1("H*")}

  test "a message with the password is stored" do
    deliver :password, password("secret")

    assert_response :ok
    assert_equal ["password", "message-1", BODY], WebhookEvent.sole.then { [it.source, it.outside_id, it.payload] }
  end

  test "a wrong password, none, or a key that is missing here is refused" do
    refuses :password, password("wrong"), {}, password("")
    refuses :password, password(""), password("secret"), keys: {}
  end

  test "a message signed as Stripe does is stored" do
    deliver :stripe_style, stripe

    assert_response :ok
    assert_equal 1, WebhookEvent.count
  end

  test "one of several Stripe signatures is enough, while its secret is being changed" do
    signature = stripe["Stripe-Signature"]
    deliver :stripe_style, {"Stripe-Signature" => signature.sub(",", ",v1=#{"0" * 64},")}

    assert_response :ok
  end

  test "a wrong, old or missing Stripe signature is refused" do
    refuses :stripe_style, stripe(secret: "other"), stripe(body: "{}"), stripe(time: 6.minutes.ago), {"Stripe-Signature" => "nonsense"}, {}
    refuses :stripe_style, stripe, stripe(secret: ""), keys: {}
  end

  test "a message signed as Discord does is stored" do
    deliver :discord_style, discord

    assert_response :ok
    assert_equal 1, WebhookEvent.count
  end

  test "a wrong or missing Discord signature is refused" do
    refuses :discord_style, discord(body: "{}"), discord.merge("X-Signature-Timestamp" => "1"), discord.merge("X-Signature-Ed25519" => "00"), {}
    refuses :discord_style, discord, keys: {}
  end

  test "a signed message that arrives again with another number around it is the same one" do
    body = JSON.generate(id: "message-1", text: "&id=2&")
    deliver :discord_style, discord(body:), body:, query: "?id=3"
    deliver(:discord_style, discord(body:).merge("Content-Type" => "application/x-www-form-urlencoded"), body:)

    assert_equal "message-1", WebhookEvent.sole.outside_id
  end

  test "the log keeps nothing of the message" do
    log = StringIO.new
    logger = ActiveSupport::Logger.new(log)
    before, ActionController::Base.logger = ActionController::Base.logger, logger
    deliver :password, password("secret")

    assert_includes log.string, "[FILTERED]"
    assert_no_match(/fas|message-1/, log.string)
  ensure
    ActionController::Base.logger = before
  end

  private

  # With the protection of forms on, as on the server.
  def deliver(hook, headers, keys: KEYS, body: BODY, query: "")
    ActionController::Base.allow_forgery_protection = true
    with_routing do |routes|
      routes.draw { post "hook", to: "hooks_test/#{hook}#create" }
      with_keys(**keys) { post "/hook#{query}", params: body.dup, headers: {"Content-Type" => "application/json", **headers} }
    end
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  def refuses(hook, *attempts, keys: KEYS)
    attempts.each do |headers|
      deliver(hook, headers, keys:)
      assert_response :unauthorized, headers.inspect
    end
    assert_empty WebhookEvent.all
  end

  def password(password) = {"Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials("postmark", password)}

  def stripe(secret: "whsec", body: BODY, time: Time.current)
    {"Stripe-Signature" => "t=#{time.to_i},v1=#{OpenSSL::HMAC.hexdigest("SHA256", secret, "#{time.to_i}.#{body}")}"}
  end

  def discord(body: BODY)
    {"X-Signature-Timestamp" => "1800000000", "X-Signature-Ed25519" => KEY.sign(nil, "1800000000#{body}").unpack1("H*")}
  end
end
