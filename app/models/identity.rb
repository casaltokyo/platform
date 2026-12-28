# An email address that can sign in, of a member or a participant. The platform creates one for each
# address it has a reason to know, and whoever reads the mail of that address is that person.
class Identity < ApplicationRecord
  # The most that mail servers accept.
  LONGEST_ADDRESS = 254

  has_many :access_codes, dependent: :delete_all
  has_many :passkeys, dependent: :delete_all
  has_many :sessions, dependent: :delete_all
  has_many :suppression_updates, dependent: :destroy
  has_one :member, -> { current }
  belongs_to :contact, optional: true, inverse_of: :identities

  # NFKC, because a Japanese keyboard can write the letters in full width.
  normalizes :email_address, with: -> { it.unicode_normalize(:nfkc).strip.downcase }
  validates :email_address, format: URI::MailTo::EMAIL_REGEXP, length: {maximum: LONGEST_ADDRESS}

  generates_token_for :newsletter
  # Only stops the mails of the Patufets, which people forward to each other.
  generates_token_for :family_messages

  def self.for(email_address) = create_or_find_by!(email_address:)
  def self.from_newsletter(secret) = find_by_token_for(:newsletter, secret)
  def self.from_family_messages(secret) = find_by_token_for(:family_messages, secret)

  def newsletter_secret = generate_token_for(:newsletter)
  def family_messages_secret = generate_token_for(:family_messages)

  def offer_passkey
    passkeys.none? && self.class.where(id:, passkey_offered_at: nil).update_all(passkey_offered_at: Time.current) == 1
  end

  # A person removes a passkey when a device is lost, so whoever has the device is signed out too.
  def remove_passkey(id, keep:)
    transaction do
      passkeys.find(id).destroy!
      sessions.where.not(id: keep).delete_all
    end
  end

  def leave_contact = Member.exists?(identity: self) ? update!(contact: nil) : destroy!

  def shut_out = [sessions, passkeys, access_codes].each(&:delete_all)
end
