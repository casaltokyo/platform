# Who sells, rents or lends something for an activity.
class Supplier < ApplicationRecord
  include PlanPiece

  has_settings :name, :supplies, :phone, :email_address, :link, :note

  # It can be one person.
  encrypts :phone, :email_address

  normalizes :supplies, :phone, :link, with: -> { it.squish.presence }
  normalizes :email_address, with: -> { Identity.normalize_value_for(:email_address, it).presence }

  validates :supplies, length: {maximum: 200}
  validates :phone, format: Contact::PHONE, allow_nil: true
  validates :email_address, format: URI::MailTo::EMAIL_REGEXP, length: {maximum: Identity::LONGEST_ADDRESS}, allow_nil: true
  validates :link, format: %r{\Ahttps?://\S+\z}, length: {maximum: 500}, allow_nil: true
end
