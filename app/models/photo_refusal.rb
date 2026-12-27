# Somebody who does not want to appear in photos. It holds for every later activity until it is lifted, and
# stays with the name and the address when the contact is deleted, to recognise the person.
class PhotoRefusal < ApplicationRecord
  include Sensitive

  belongs_to :contact, optional: true
  belongs_to :added_by, class_name: "Member", optional: true
  belongs_to :lifted_by, class_name: "Member", optional: true

  encrypts :name

  # On the page about photos, when signing up, by a message that a member read, or in the old site.
  enum :source, %w[photo_page sign_up message old_site].index_by(&:itself), validate: true

  normalizes :name, with: -> { it.unicode_normalize(:nfkc).squish }
  normalizes :email_address, with: -> { Identity.normalize_value_for(:email_address, it).presence }

  validates :name, presence: true, length: {maximum: 100}
  # The program recognises the person by it. A member can also write down somebody without one.
  validates :email_address, presence: true, if: :photo_page?
  validates :email_address, format: URI::MailTo::EMAIL_REGEXP, length: {maximum: Identity::LONGEST_ADDRESS}, allow_nil: true

  scope :standing, -> { where(lifted_at: nil) }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  # Whether it only says again what somebody has said.
  def repeated? = self.class.standing.where(email_address:, contact_id:).any? { Contact.fold(it.name) == Contact.fold(name) }

  def lift(by:) = with_lock { update! lifted_at: Time.current, lifted_by: by unless lifted_at }

  def outlive(contact) = update!(contact: nil, email_address: email_address || contact.email_address)
end
