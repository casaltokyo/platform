# The number a passkey has to sign. It travels in the page, signed by the server, and becomes a row
# when an answer to it arrives: the unique index then lets one answer through. A row for each page
# would let any visitor fill the table.
class PasskeyChallenge < ApplicationRecord
  # A page renews it after two and a half minutes, and the window of the browser that asks for the finger
  # closes after 2 (config/initializers/webauthn.rb). Together they stay under this.
  LIFETIME = 5.minutes

  def self.sign(challenge, purpose:) = verifier.generate(challenge, purpose:, expires_in: LIFETIME)

  def self.spend(token, purpose:)
    verifier.verified(token, purpose:)&.tap { create!(challenge: it) }
  rescue ActiveRecord::RecordNotUnique
    nil
  end

  def self.forget_old = where(created_at: ...1.day.ago).delete_all
  def self.verifier = Rails.application.message_verifier("passkey challenge")
  private_class_method :verifier
end
