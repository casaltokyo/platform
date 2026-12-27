# The public half of a key that stays in somebody's phone or computer.
class Passkey < ApplicationRecord
  DEVICES = %w[iPhone iPad Android Windows Mac Linux]

  Request = Data.define(:options, :challenge_token)

  belongs_to :identity

  class << self
    def request
      options = WebAuthn::Credential.options_for_get(user_verification: "required")
      Request.new(options:, challenge_token: PasskeyChallenge.sign(options.challenge, purpose: :sign_in))
    end

    def authenticate(answer, challenge_token)
      challenge = PasskeyChallenge.spend(challenge_token, purpose: :sign_in) or return
      credential = WebAuthn::Credential.from_get(answer)
      find_by(webauthn_id: credential.id)&.tap { it.accept credential, challenge }
    rescue WebAuthn::Error => error
      refused error
    end

    def request_for(identity)
      options = WebAuthn::Credential.options_for_create(
        user: {id: WebAuthn.standard_encoder.encode(identity.id), name: identity.email_address, display_name: identity.email_address},
        exclude: identity.passkeys.pluck(:webauthn_id),
        authenticator_selection: {resident_key: "required", require_resident_key: true, user_verification: "required"}
      )
      Request.new(options:, challenge_token: PasskeyChallenge.sign(options.challenge, purpose: purpose_for(identity)))
    end

    # The lock reads the session again: one that was closed while the phone made the key adds nothing.
    def add(session, answer, challenge_token, user_agent:)
      challenge = PasskeyChallenge.spend(challenge_token, purpose: purpose_for(session.identity)) or return
      credential = WebAuthn::Credential.from_create(answer)
      credential.verify challenge, user_verification: true
      session.with_lock do
        session.identity.passkeys.create!(webauthn_id: credential.id, public_key: credential.public_key, sign_count: credential.sign_count, device: DEVICES.find { user_agent.to_s.include? it })
      end.tap { AccessMailer.passkey_added(it).deliver_later }
    rescue WebAuthn::Error => error
      refused error
    end

    private

    # The person only reads that it does not work, so the log is the one place that says why.
    def refused(error) = Rails.logger.warn("Passkey refused: #{error.class}").then { nil }

    def purpose_for(identity) = "add to #{identity.id}"
  end

  # Under a lock, because two answers could pass the check of the counter together. The counter stays
  # at 0 in a passkey that is copied between devices, which the gem accepts.
  def accept(credential, challenge)
    with_lock do
      credential.verify challenge, public_key:, sign_count:, user_verification: true
      raise WebAuthn::VerificationError, "The passkey names another person" unless credential.raw_user_handle == identity_id

      update! sign_count: credential.sign_count, last_used_at: Time.current
    end
  end
end
