# What a form of the site asks whoever writes to the Casal: the name, the address for the answer, and to accept
# that their data go abroad. The class says the name of its FORM for the consent, has a language and an
# email_address, and keeps the rest with keep_for(contact).
module SentByVisitor
  extend ActiveSupport::Concern

  # Two of them with a space fit in the name of a contact.
  LONGEST_NAME = 49

  included do
    attribute :given_name, :string
    attribute :family_name, :string

    normalizes :given_name, :family_name, with: Contact::TIDY
    normalizes :email_address, with: -> { Identity.normalize_value_for(:email_address, it) }

    with_options unless: :persisted? do
      validates :given_name, :family_name, presence: true, length: {maximum: LONGEST_NAME}
      validates :email_address, format: URI::MailTo::EMAIL_REGEXP, length: {maximum: Identity::LONGEST_ADDRESS}
    end
  end

  # known is the contact of whoever is signed in. False, and nothing is kept, when something is missing.
  def send_in(known:, questions:, answer:)
    return false if invalid?

    ApplicationRecord.transaction do
      contact = known || Contact.of_visitor(email_address, name: full_name, language:, **more_about_contact)
      next true if Consent.give(contact, questions, answer:, form: self.class::FORM, proven: known.present?) && keep_for(contact)

      errors.add :base, :consent, message: I18n.t("open.consents.missing")
      raise ActiveRecord::Rollback
    end || false
  end

  # In Japanese the family name comes first, but not in names written in our letters.
  def full_name
    names = [given_name, family_name].compact
    names.reverse! if language == "ja" && names.none?(/\p{Latin}/)
    names.join(" ")
  end

  private

  # The contact can be one that was here before.
  def trial_by?(contact) = contact.test_data || Part.trying?

  # What else the form tells about somebody new.
  def more_about_contact = {}
end
