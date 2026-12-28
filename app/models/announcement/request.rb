# The form where another group asks us to spread its news. It becomes a conversation, which somebody answers, with
# the announcement that a member can approve.
class Announcement::Request
  include ActiveModel::API
  include ActiveModel::Attributes
  include ActiveModel::Attributes::Normalization

  FORM = "announcement"
  LONGEST = 3_000
  LONGEST_TITLE = 100
  FURTHEST = 1.year

  attribute :body, :string
  attribute :email_address, :string
  attribute :ends_on, :date
  attribute :language, :string
  attribute :link, :string
  attribute :organization, :string
  attribute :title, :string

  # After the attributes, which they normalize.
  include SentByVisitor
  include Announcement::Details

  normalizes :body, with: Message::TIDY
  normalizes :title, with: -> { it.squish.presence }

  validates :body, presence: true, length: {maximum: LONGEST}
  validates :title, presence: true, length: {maximum: LONGEST_TITLE}
  validates :ends_on, presence: true
  validates :ends_on, comparison: {greater_than_or_equal_to: -> { Date.current }, message: :past}, allow_nil: true
  validates :ends_on, comparison: {less_than_or_equal_to: -> { FURTHEST.from_now.to_date }, message: :too_far}, allow_nil: true

  private

  # The answer goes to the address that was typed, also when somebody else is signed in.
  def keep_for(contact)
    test_data = contact.test_data
    conversation = Conversation.begin_with(message_to_board, contact:, email_address:, name: full_name, subject: title, language:, test_data:)
    announcement = Announcement.create!(organization:, link:, ends_on:, conversation:, test_data:)
    announcement.save_draft language, seen: nil, by: nil, title:, blocks: [{kind: "text", body: paragraphs}]
  end

  # In the language of whoever wrote, because the mail with the answer quotes it.
  def message_to_board
    facts = {organization:, link:, ends_on: I18n.l(ends_on, format: :long, locale: language)}.compact
    [facts.map { |name, value| I18n.t("open.announcement_requests.message.#{name}", value:, locale: language) }.join("\n"), body].join("\n\n")
  end

  # Nothing that was typed is HTML.
  def paragraphs = body.split(/\n{2,}/).map { "<p>#{ERB::Util.html_escape(it).gsub("\n", "<br>")}</p>" }.join
end
