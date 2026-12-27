require "test_helper"
require "support/passkey_device"

# With real transactions, on two connections.
class RemovalRaceTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false

  teardown { [Session, Passkey, PasskeyChallenge, AccessCode].each(&:delete_all) }

  test "a passkey that is removed while it signs in leaves no session open" do
    device = PasskeyDevice.new
    request = Passkey.request_for(identities(:carla))
    passkey = Passkey.add(identities(:carla).sessions.create!(opened_by: :email), device.make(request), request.challenge_token, user_agent: "")
    request = Passkey.request

    before_the_session_opens -> { Identity.find(passkey.identity_id).remove_passkey passkey.id, keep: nil } do
      post passkey_session_path, params: {answer: device.answer(request).to_json, challenge_token: request.challenge_token}
    end

    assert_redirected_to account_path
    assert_empty Passkey.all
    assert_empty Session.all
  end

  test "a member who is removed while a code or a link signs in has no session open" do
    [
      -> { patch access_code_path, params: {code: it.code} },
      -> { post access_link_path, params: {secret: it.secret} }
    ].each_with_index do |sign_in, index|
      name = "Dolors #{index}"
      member = Member.create!(name:, email_address: "dolors#{index}@example.com")
      post sign_in_path, params: {email: member.email_address}
      access_code = member.identity.access_codes.sole

      before_the_session_opens -> { Member.find(member.id).remove(by: Member.find_by!(name: "Anna Prova")) } do
        sign_in.call access_code
      end

      assert_redirected_to gestio_root_path
      assert_predicate member.reload.removed_at, :present?
      assert_empty Session.all
    end
  end

  private

  # The removal gets half a second to finish first. When the sign-in holds the database, it comes after.
  def before_the_session_opens(removal)
    open_session = Open::BaseController.instance_method(:open_session)
    thread = nil
    Open::BaseController.define_method(:open_session) do |*args, **options|
      thread = Thread.new { Rails.application.executor.wrap(&removal) }
      thread.join 0.5
      open_session.bind_call(self, *args, **options)
    end
    yield
    thread.join
  ensure
    Open::BaseController.remove_method :open_session
  end
end
