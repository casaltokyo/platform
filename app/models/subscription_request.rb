# Somebody typed an address in the box of the newsletter. Nobody is subscribed until the person who reads
# the mail of that address presses the button behind the link.
class SubscriptionRequest < ApplicationRecord
  include Sensitive

  LIFETIME = 7.days

  belongs_to :edition
  belongs_to :policy_edition, class_name: "Edition"

  normalizes :email_address, with: -> { Identity.normalize_value_for(:email_address, it) }
  validates :email_address, format: URI::MailTo::EMAIL_REGEXP, length: {maximum: Identity::LONGEST_ADDRESS}

  before_create -> { self.test_data ||= Part.trying? }

  generates_token_for :confirmation

  after_create_commit -> { NewsletterMailer.confirmation(self).deliver_later }

  class << self
    def from_link(secret) = find_by_token_for(:confirmation, secret)&.then { it if it.usable? }
    def forget_old = where(created_at: ...LIFETIME.ago).delete_all
  end

  # Whoever asked has read a text that visitors may no longer see, and then has to read the one of now.
  def usable? = created_at.after?(LIFETIME.ago) && (confirmed_at || [edition, policy_edition].all?(&:live?)).present?

  def secret = generate_token_for(:confirmation)

  # Only once: since then the person can have left, or the board can have deleted the contact. Then there is no
  # identity to give.
  def confirm
    with_lock do
      next unless usable?

      subscribe_reader unless confirmed_at
      Identity.find_by(email_address:)
    end
  end

  private

  def subscribe_reader
    contact = Contact.of_visitor(email_address, language:, test_data:)
    # The page promises mail at this address, and the main one can be dead.
    contact.update! email_address:, language: contact.language || language
    contact.subscribe(%w[general], source: :site, test_data: test_data || contact.test_data, sentence: edition.owner, edition:, policy_edition:)
    update! confirmed_at: Time.current
  end
end
