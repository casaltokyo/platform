require "test_helper"
require "support/passkey_device"

class PasskeyTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @identity = identities(:anna)
    @session = @identity.sessions.create!(opened_by: :email)
    @device = PasskeyDevice.new
  end

  test "a passkey made at one address signs in at the other" do
    passkey = add

    [PasskeyDevice::OLD_SITE, PasskeyDevice::NEW_SITE].each { |at| assert_equal passkey, sign_in(at:) }
    assert_predicate passkey.reload.last_used_at, :present?
  end

  test "one presented from any other address is refused" do
    add

    %w[http://altres.casal.localhost http://casal.localhost http://www.casal.localhost.example.com http://nou https://nou.casal.localhost].each { |at| assert_nil sign_in(at:), at }
    assert_nil sign_in(cross_origin: true)
    assert_predicate sign_in, :present?
  end

  test "a session that is closed while the phone makes the passkey adds none, and says nothing by mail" do
    Session.find(@session.id).destroy!

    assert_no_enqueued_jobs { assert_raises(ActiveRecord::RecordNotFound) { add } }
    assert_empty Passkey.all
  end

  test "a refused passkey says why in the log, and nothing about the person" do
    log = StringIO.new
    Rails.logger.broadcast_to(logger = ActiveSupport::Logger.new(log))
    add(at: "http://altres.casal.localhost")

    assert_match "Passkey refused: WebAuthn::OriginVerificationError", log.string
    assert_no_match "anna@example.com", log.string.lines.grep(/refused/).sole
  ensure
    Rails.logger.stop_broadcasting_to logger
  end

  test "one made at any other address is refused" do
    assert_nil add(at: "http://altres.casal.localhost")
    assert_empty Passkey.all
  end

  test "a challenge that nobody answers leaves no row" do
    assert_no_difference(-> { PasskeyChallenge.count }) { Passkey.request }
  end

  # A counter that stays at 0, because one that goes up would refuse the second answer by itself.
  test "the same answer sent twice works once" do
    add
    Passkey.update_all sign_count: 0
    request = Passkey.request
    answer = @device.answer(request, sign_count: 0)

    assert_predicate Passkey.authenticate(answer, request.challenge_token), :present?
    assert_nil Passkey.authenticate(answer, request.challenge_token)
  end

  test "the browser gives up while the oldest challenge of a page still counts" do
    renewed_after = 2.5.minutes

    [Passkey.request, Passkey.request_for(identities(:anna))].each do |request|
      assert_operator renewed_after + (request.options.timeout / 1000).seconds, :<, PasskeyChallenge::LIFETIME
    end
  end

  test "an answer to a challenge of more than 5 minutes ago is refused" do
    add
    request = Passkey.request
    travel 4.minutes
    assert_predicate Passkey.authenticate(@device.answer(request), request.challenge_token), :present?

    request = Passkey.request
    travel 5.minutes + 1.second
    assert_nil Passkey.authenticate(@device.answer(request), request.challenge_token)
  end

  test "an answer to another challenge is refused" do
    add

    assert_nil Passkey.authenticate(@device.answer(Passkey.request), Passkey.request.challenge_token)
  end

  test "a challenge serves only for what it was made for" do
    request = Passkey.request_for(identities(:bernat))
    assert_nil Passkey.add(@session, @device.make(request), request.challenge_token, user_agent: "")

    sign_in_token = Passkey.request.challenge_token
    assert_nil PasskeyChallenge.spend(sign_in_token, purpose: "add to #{@identity.id}")
    assert_predicate PasskeyChallenge.spend(sign_in_token, purpose: :sign_in), :present?
  end

  test "a passkey whose counter is always 0 keeps working" do
    add
    Passkey.update_all sign_count: 0

    3.times { assert_predicate sign_in(sign_count: 0), :present? }
  end

  test "a counter that goes back or stays is refused" do
    add
    assert_predicate sign_in(sign_count: 10), :present?

    [9, 10, 0].each { assert_nil sign_in(sign_count: it), it.to_s }
    assert_equal 10, Passkey.sole.sign_count
    assert_predicate sign_in(sign_count: 11), :present?
  end

  test "the counter is read again under the lock, so a second answer with the same one is refused" do
    add
    first, second = Array.new(2) { Passkey.sole }
    answers = Array.new(2) { Passkey.request.then { |request| [WebAuthn::Credential.from_get(@device.answer(request, sign_count: 10)), request.options.challenge] } }

    first.accept(*answers.first)
    assert_raises(WebAuthn::SignCountVerificationError) { second.accept(*answers.last) }
  end

  test "an answer without the fingerprint, face or screen lock is refused" do
    assert_nil add(user_verified: false)

    @device = PasskeyDevice.new
    add
    assert_nil sign_in(user_verified: false)
    assert_predicate sign_in, :present?
  end

  test "an answer that names another person, or nobody, is refused" do
    add

    assert_nil sign_in(user_handle: identities(:bernat).id)
    assert_nil sign_in(user_handle: nil)
    assert_predicate sign_in, :present?
  end

  test "a removed passkey opens nothing" do
    passkey = add
    @identity.remove_passkey passkey.id, keep: nil

    assert_nil sign_in
  end

  test "adding one names the device and sends a mail that says so" do
    passkey = perform_enqueued_jobs { add(user_agent: "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X)") }

    assert_equal "iPhone", passkey.device
    assert_equal "Mac", add(user_agent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)").device
    assert_nil add(user_agent: "curl").device
    mail = Fake::PostmarkGateway.sent.sole[:mail]
    assert_equal ["anna@example.com"], mail.to
    assert_includes mail.text_part.decoded, "iPhone"
  end

  test "a device that has a passkey is not asked for a second one" do
    passkey = add

    assert_equal [passkey.webauthn_id], Passkey.request_for(@identity).options.exclude_credentials.pluck(:id)
    assert_empty Passkey.request_for(identities(:bernat)).options.exclude_credentials
  end

  test "used challenges are deleted when their time is long over" do
    add
    travel 25.hours
    RetentionJob.perform_now

    assert_empty PasskeyChallenge.all
  end

  private

  def add(user_agent: "", **)
    request = Passkey.request_for(@identity)
    Passkey.add @session, @device.make(request, **), request.challenge_token, user_agent:
  end

  def sign_in(**)
    request = Passkey.request
    Passkey.authenticate @device.answer(request, **), request.challenge_token
  end
end
