# One request to sign in by email: a code to type in the window that asked, and a link. Neither is
# stored. Both come from the row's id and the server's key, so a copy of the database opens nothing.
#
# A request for an address that nobody knows is a row without an identity, so that it takes the same
# work, and the same time, as any other.
class AccessCode < ApplicationRecord
  LIFETIME = 15.minutes
  TRIES = 5
  # For all the codes of one person, so that nobody guesses for weeks.
  TRIES_IN_A_DAY = 50

  belongs_to :identity, optional: true

  generates_token_for :link

  def self.ask(email_address)
    create!(identity: Identity.find_by(email_address:)).tap { AccessMailer.code(it).deliver_later }
  end

  def self.from_link(secret) = find_by_token_for(:link, secret)&.then { it if it.usable? }
  def self.forget_old = where(created_at: ...1.day.ago).delete_all

  def usable? = identity.present? && used_at.nil? && wrong_tries < TRIES && created_at.after?(LIFETIME.ago)

  def code
    format "%06d", OpenSSL::HMAC.digest("SHA256", Rails.application.key_generator.generate_key("access code"), id).unpack1("Q>") % 1_000_000
  end

  def secret = generate_token_for(:link)

  def use = with_lock { identity.tap { update! used_at: Time.current } if usable? }

  # A Japanese keyboard can write the digits in full width. When somebody has guessed too much, the
  # link in the mail still opens, so nobody is locked out.
  def use_with(typed)
    with_lock do
      right = ActiveSupport::SecurityUtils.secure_compare(typed.to_s.unicode_normalize(:nfkc).gsub(/\D/, ""), code)
      next use if right && self.class.where(identity_id:, created_at: 1.day.ago..).sum(:wrong_tries) < TRIES_IN_A_DAY

      # Not after the last try: one request would use up the tries of the whole day. Nor for the right
      # code, whose link must go on working.
      increment! :wrong_tries if !right && wrong_tries < TRIES
      nil
    end
  end
end
