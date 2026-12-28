# A browser where somebody is signed in. The browser holds the row's id, signed with the server's key.
class Session < ApplicationRecord
  LIFETIME = 90.days
  IDLE_TIMEOUT = 30.days
  FRESH_FOR = 15.minutes
  # Recording the use at most this often keeps a write off most requests.
  USE_INTERVAL = 1.hour

  belongs_to :identity

  enum :opened_by, %w[email passkey].index_by(&:itself), prefix: true
  attribute :last_used_at, default: -> { Time.current }

  # That the page with which a family deletes itself was opened in time. Whoever reads it has as long again to send it.
  generates_token_for :family_deletion, expires_in: FRESH_FOR

  scope :active, -> { where(last_used_at: IDLE_TIMEOUT.ago.., created_at: LIFETIME.ago..) }

  def self.resume(id) = active.find_by(id:)&.tap(&:record_use)
  def self.forget_old = where(last_used_at: ...IDLE_TIMEOUT.ago).or(where(created_at: ...LIFETIME.ago)).delete_all

  def record_use
    update_columns(last_used_at: Time.current) if last_used_at.before? USE_INTERVAL.ago
  end

  def fresh_from_email?(at: Time.current) = opened_by_email? && created_at.after?(at - FRESH_FOR)
end
