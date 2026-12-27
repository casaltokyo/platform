# Somebody typed an address in the box of the newsletter. Nobody is subscribed until the person who reads
# the mail of that address presses the button behind the link.
class SubscriptionRequest < ApplicationRecord
  include Sensitive

  LIFETIME = 7.days

  belongs_to :edition
  belongs_to :policy_edition, class_name: "Edition"

  normalizes :email_address, with: -> { Identity.normalize_value_for(:email_address, it) }
  validates :email_address, format: URI::MailTo::EMAIL_REGEXP, length: {maximum: Identity::LONGEST_ADDRESS}

  generates_token_for :confirmation

  after_create_commit -> { NewsletterMailer.confirmation(self).deliver_later }

  class << self
    def from_link(secret) = find_by_token_for(:confirmation, secret)&.then { it if it.usable? }
    def forget_old = where(created_at: ...LIFETIME.ago).delete_all
  end

  def usable? = created_at.after?(LIFETIME.ago)
  def secret = generate_token_for(:confirmation)

  # Gives the identity. The second time it only leads there, because the person can have left since.
  def confirm
    with_lock do
      contact = Contact.for(email_address, language:)
      unless confirmed_at
        contact.update! language: contact.language || language
        contact.subscribe %w[general], source: :site, sentence: edition.owner, **slice(:edition, :policy_edition).symbolize_keys
        update! confirmed_at: Time.current
      end
      Identity.find_by!(email_address:)
    end
  end
end
