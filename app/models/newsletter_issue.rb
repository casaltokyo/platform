# One mail to everybody who receives a subject of the newsletter. Its texts have editions, like those of a
# page: the title is the subject of the mail, and publishing one is how a member approves it.
class NewsletterIssue < ApplicationRecord
  include Editioned

  has_settings :subject

  WELCOME = Rails.root.join("config/first_newsletter.yml")

  enum :subject, Subscription::SUBJECTS.index_by(&:itself), default: "general", validate: true, scopes: false, instance_methods: false
  # The first one that leaves the platform: it says that the site is new and why the person gets it.
  enum :purpose, {welcome: "welcome"}

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  # As drafts, for the board to complete. Each deploy asks for it, and one that is here stays as it is.
  def self.write_welcome
    transaction do
      next if welcome.exists?

      issue = create!(purpose: "welcome")
      YAML.load_file(WELCOME).each { |language, text| issue.save_draft language, seen: nil, by: nil, title: text["title"], blocks: [{kind: "text", body: text["body"]}] }
    end
  end

  def publishable? = true
  def previewable? = true
  def needed? = welcome?
  def block_kinds = %w[activity_card text picture button]
  def gaps(edition) = edition.in_brackets

  def subject_name(locale = I18n.locale) = Subscription.name_of(subject, locale:)

  # What a new one begins with, in the order that readers know: the activities, those that only have a date,
  # and what is not an activity. What is in square brackets has to be written or deleted.
  def first_blocks(language)
    announced, with_details = activities_to_tell(language).partition(&:save_the_date?)
    words = -> { I18n.t(it, scope: "newsletter.issue", locale: language) }
    section = ->(heading, gap = nil) { {kind: "text", body: "<h2>#{heading}</h2>#{"<p>[#{gap}]</p>" if gap}"} }

    [
      *([section[words[:upcoming]], *cards(with_details)] if with_details.any?),
      *([section[words[:"later.#{season_of announced.first}"]], *cards(announced)] if announced.any?),
      section[words[:news], words[:news_gap]],
      section[words[:others], words[:others_gap]]
    ]
  end

  private

  def activities_to_tell(language)
    told = %w[general activities].include?(subject) ? :everybody : :own_list
    Activity.shown_in(language).not_cancelled.upcoming.where(kind_name: Activity::Kind.names { it.newsletter == told }).to_a
  end

  def cards(activities) = activities.map { {kind: "activity_card", activity_id: it.id} }

  def season_of(activity) = %w[winter spring summer autumn][activity.starts_at.month % 12 / 3]

  def attributes_to_duplicate = super.merge(subject:)
end
