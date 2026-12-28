# What somebody wrote in the contact form. It waits here until it is in the inbox or, while that part is off, in the
# mail to the board, and then goes away.
class ContactMessage < ApplicationRecord
  include Claimable
  include Sensitive

  LONGEST = 10_000
  # Two of them with a space fit in the name of a contact.
  LONGEST_NAME = 49

  # The form asks for it, and the database too.
  belongs_to :contact, optional: true

  attribute :given_name, :string
  attribute :family_name, :string

  encrypts :name, :subject, :body

  normalizes :given_name, :family_name, with: Contact::TIDY
  normalizes :email_address, with: -> { Identity.normalize_value_for(:email_address, it) }
  normalizes :body, with: Message::TIDY

  with_options on: :create do
    validates :given_name, :family_name, presence: true, length: {maximum: LONGEST_NAME}
    validates :email_address, format: URI::MailTo::EMAIL_REGEXP, length: {maximum: Identity::LONGEST_ADDRESS}
    validates :body, presence: true, length: {maximum: LONGEST}
  end

  before_validation -> { self.name = full_name }, on: :create

  def self.forget_old = where(created_at: ...Conversation::KEPT_FOR.ago).find_each(&:destroy!)

  # known is the contact of whoever is signed in, and phone is for somebody new. False, and nothing is kept, when something is missing.
  def send_in(known:, questions:, answer:, phone: nil, form: "contact")
    return false if invalid?

    transaction do
      self.contact = known || Contact.for(email_address, name:, phone:, language:)
      self.test_data = contact.test_data
      next true if Consent.give(contact, questions, answer:, form:, proven: known.present?) && save

      errors.add :base, :consent, message: I18n.t("open.contact_messages.consent_missing")
      raise ActiveRecord::Rollback
    end || false
  end

  def finish!(**)
    transaction do
      super
      destroy!
    end
  end

  private

  # In Japanese the family name comes first, but not in names written in our letters.
  def full_name
    names = [given_name, family_name].compact
    names.reverse! if language == "ja" && names.none?(/\p{Latin}/)
    names.join(" ")
  end

  def work_and_finish
    return super unless Part.on?(:inbox)

    transaction do
      Conversation.begin_with body, subject:, contact:, email_address:, name:, language:, test_data:
      finish!
    end
  end

  def work = ContactMessageMailer.to_board(self).deliver_now
end
