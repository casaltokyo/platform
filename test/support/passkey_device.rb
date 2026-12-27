require "webauthn/fake_client"

# A phone with passkeys, for tests without a browser. It keeps its keys from one address to another.
class PasskeyDevice
  NEW_SITE = "http://nou.casal.localhost"
  OLD_SITE = "http://www.casal.localhost"

  attr_reader :person

  def initialize = @authenticator = WebAuthn::FakeAuthenticator.new

  def make(request, at: NEW_SITE, **)
    @person = WebAuthn.standard_encoder.decode(request.options.user.id)
    client(at).create(challenge: request.options.challenge, rp_id: request.options.rp.id, user_verified: true, **)
  end

  def answer(request, at: NEW_SITE, rp_id: request.options.rp_id, user_handle: person, cross_origin: nil, **)
    client(at, cross_origin:).get(challenge: request.options.challenge, rp_id:, user_verified: true, user_handle:, **)
  end

  private

  def client(origin, **) = WebAuthn::FakeClient.new(origin, **, authenticator: @authenticator)
end
