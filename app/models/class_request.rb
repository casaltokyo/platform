# The form of somebody who wants classes. What they choose goes to the inbox as a message with a subject, and there the
# board agrees the hours with them before it offers a pack or a course.
class ClassRequest
  include ActiveModel::Model
  include ActiveModel::Attributes
  include ActiveModel::Attributes::Normalization

  FORM = "class_request"
  LEVELS = %w[none a1 a2 b1 b2 c1 c2]
  KINDS = %w[private group exam other]
  LONGEST_TEXT = 1000

  %i[email_address family_name given_name kind language level note phone times].each { attribute it, :string }

  # After the attributes, which it normalizes.
  include SentByVisitor

  normalizes :phone, with: Contact::TIDY
  normalizes :note, :times, with: -> { it.strip.presence }

  validates :phone, format: Contact::PHONE, allow_nil: true
  validates :level, inclusion: LEVELS
  validates :kind, inclusion: KINDS
  validates :times, presence: true
  validates :note, :times, length: {maximum: LONGEST_TEXT}

  private

  # It waits like any other message until it is in the inbox.
  def keep_for(contact)
    ContactMessage.create! contact:, test_data: trial_by?(contact), given_name:, family_name:, email_address:, language:, subject: I18n.t("class_requests.subject"), body: in_words
  end

  def more_about_contact = {phone:}

  # In the language of the person: it is what they wrote, and the answer comes in the same one.
  def in_words
    {kind: in_list(KINDS, :kinds, kind), level: in_list(LEVELS, :levels, level), times:, phone:, note:}.compact.map { |name, value| "#{I18n.t(name, scope: "class_requests.lines")}: #{value}" }.join("\n")
  end

  def in_list(list, scope, value) = value.in?(list) ? I18n.t(value, scope: [:class_requests, scope]) : ""
end
