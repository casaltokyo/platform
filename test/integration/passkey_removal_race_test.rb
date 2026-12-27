require "test_helper"
require "support/passkey_device"

# With real transactions, on two connections.
class PasskeyRemovalRaceTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false

  teardown { [Session, Passkey, PasskeyChallenge].each(&:delete_all) }

  test "a passkey that is removed while it signs in leaves no session open" do
    device = PasskeyDevice.new
    request = Passkey.request_for(identities(:carla))
    passkey = Passkey.add(identities(:carla).sessions.create!(opened_by: :email), device.make(request), request.challenge_token, user_agent: "")
    request = Passkey.request
    removal = nil

    # The controller reads the identity after it accepts the passkey and before it opens the session.
    remove = lambda do |event|
      next if removal || !event.payload[:sql].start_with?('SELECT "identities"')

      removal = Thread.new { Rails.application.executor.wrap { Identity.find(passkey.identity_id).remove_passkey passkey.id, keep: nil } }
      removal.join 0.5
    end
    ActiveSupport::Notifications.subscribed(remove, "sql.active_record") do
      post passkey_session_path, params: {answer: device.answer(request).to_json, challenge_token: request.challenge_token}
    end
    removal.join

    assert_redirected_to account_path
    assert_empty Passkey.all
    assert_empty Session.all
  end
end
