# Somebody of the board. The row stays after the removal, to say who did it.
class Member < ApplicationRecord
  belongs_to :identity
  belongs_to :added_by, class_name: "Member", optional: true
  belongs_to :removed_by, class_name: "Member", optional: true
  has_one :discord_account
  has_many :discord_link_codes

  scope :current, -> { where(removed_at: nil) }
  scope :removed, -> { where.not(removed_at: nil) }

  delegate :email_address, to: :identity, allow_nil: true

  # Read again inside the transaction: whoever was removed a moment ago lets nobody in.
  before_validation(on: :create) { self.class.current.find added_by_id if added_by_id }

  validates :name, presence: true, length: {maximum: 100}
  validates :email_address, format: URI::MailTo::EMAIL_REGEXP, length: {maximum: Identity::LONGEST_ADDRESS}
  validate(on: :create) { errors.add :email_address, :taken if self.class.address? email_address }

  # Somebody who tried the site before stays, with what the board keeps of them as a person.
  after_create -> { [identity, identity.contact].compact.each { it.update! test_data: false } }, unless: :test_data

  def self.with_address(email_address) = current.joins(:identity).find_by(identities: {email_address:})
  def self.address?(email_address) = with_address(email_address).present?

  # For a copy of something that somebody had to do.
  def self.if_current(member) = (member if member&.current?)

  def current? = removed_at.nil?

  def email_address=(address)
    self.identity = Identity.find_or_initialize_by(email_address: address)
  end

  # As a person among the others, for what is not of the board, such as money that is owed to them.
  def contact = identity.contact || Contact.for(email_address, name:, test_data:)

  # Says whether it was done. Nobody removes themselves, so somebody is always left, also when two
  # members remove each other at the same moment.
  def remove(by:)
    transaction do
      next false if by == self || by.reload.removed_at

      lock!
      next false if removed_at

      update! removed_at: Time.current, removed_by: by
      identity.shut_out
      discord_account&.destroy!
      discord_link_codes.delete_all
      true
    end
  end
end
