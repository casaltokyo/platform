# Somebody who does not want to appear in photos. It holds for every later activity until it is lifted, and is deleted
# that night. When the contact is deleted it stays with the name and the address, to recognise the person.
class PhotoRefusal < ApplicationRecord
  include Sensitive

  belongs_to :contact, optional: true
  belongs_to :added_by, class_name: "Member", optional: true
  belongs_to :lifted_by, class_name: "Member", optional: true

  encrypts :name

  enum :source, %w[photo_page sign_up message old_site].index_by(&:itself), validate: true

  normalizes :name, with: -> { it.unicode_normalize(:nfkc).squish }
  normalizes :email_address, with: -> { Identity.normalize_value_for(:email_address, it).presence }

  # A contact without a name is written down by the address.
  validates :name, presence: true, length: {maximum: Identity::LONGEST_ADDRESS}
  validates :email_address, presence: true, if: :photo_page?
  validates :email_address, format: URI::MailTo::EMAIL_REGEXP, length: {maximum: Identity::LONGEST_ADDRESS}, allow_nil: true

  scope :standing, -> { where(lifted_at: nil) }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  def self.forget_lifted = where.not(lifted_at: nil).delete_all

  def standing? = lifted_at.nil?

  def repeated? = self.class.standing.where(email_address:, contact_id:, test_data:).any? { Contact.fold(it.name) == Contact.fold(name) }

  # Whether somebody has the same name, without capitals or accents.
  def names?(other) = Contact.fold(name).then { it.present? && it == Contact.fold(other) }

  # Whether it is of one of these people. One that knows its contact does not go by the address.
  def of?(contact_ids:, email_addresses:)
    contact_id ? contact_id.in?(contact_ids) : email_address.present? && email_address.in?(email_addresses)
  end

  def lift(by:) = with_lock { update! lifted_at: Time.current, lifted_by: by unless lifted_at }

  def copy(**) = dup.update!(created_at:, **)

  def outlive(contact) = update!(contact: nil, email_address: email_address || contact.email_address)
end
