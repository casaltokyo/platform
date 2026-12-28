# What another group asks us to spread. It is on the community page from when a member approves it, with a text
# in both languages, until the end of its last day.
#
# Most of them begin as a conversation of the inbox, which has what the group wrote. See Announcement::Request.
class Announcement < ApplicationRecord
  include PubliclyShown
  include Editioned
  include Details

  shown_as "an"
  has_settings :organization, :link, :ends_on

  belongs_to :approved_by, class_name: "Member", optional: true
  belongs_to :conversation, optional: true

  validates :ends_on, presence: true, if: :approved?

  # It leaves by itself.
  after_save -> { EdgePurge.ask_at gone_from, purge_tags }, if: -> { approved? && gone_from.future? && (saved_change_to_ends_on? || saved_change_to_approved_at?) }

  scope :approved, -> { where.not(approved_at: nil) }
  scope :current, -> { approved.where(ends_on: Date.current..).order(:ends_on, :id) }
  scope :shown_in, ->(language) { current.with_live_edition(language) }
  # Those that wait for a member come first.
  scope :for_members, -> { order(arel_table[:approved_at].not_eq(nil), id: :desc) }

  def approved? = approved_at.present?
  def ended? = ends_on.present? && ends_on.past?
  def current? = approved? && !ended?

  # What a member has read before approving.
  def mark = [settings_mark, *newest_editions.map(&:mark)].join(" ")

  # Why it cannot be approved now, by the names of gestio.announcements.obstacles.
  def obstacles
    [*Edition::LANGUAGES.filter_map { obstacle_in it }, (:no_last_day unless ends_on), (:ended if ended?)].compact
  end

  # Publishes both texts. False when something is missing, or is not what the member saw.
  def approve(by:, seen:)
    with_lock do
      next true if approved?
      next false if mark != seen || obstacles.any?

      newest_editions.each { it.publish(by:) || raise(ActiveRecord::RecordInvalid, it) }
      update! approved_at: Time.current, approved_by: by
    end
  end

  # Its texts stay as they are, for when it is approved again.
  def take_off = update!(approved_at: nil, approved_by: nil)

  def block_kinds = %w[text]
  def needs_words? = true

  # Until it is approved, both texts are published at once.
  def publishable? = approved?
  def unpublishable_because = "announcement_not_approved"
  # It is on the page in both languages, or on none.
  def withdrawable? = !approved?
  def needed_because = "announcement_approved"

  private

  def obstacle_in(language)
    newest = newest_edition(language)
    if newest.nil? then :"no_text_#{language}"
    elsif newest.outdated? then :"outdated_#{language}"
    elsif !newest.ready_to_publish? then :"not_valid_#{language}"
    end
  end

  def gone_from = ends_on.next_day.in_time_zone

  # No page shows one that nobody has approved.
  def purge_from_edge = (super if approved? || approved_at_before_last_save)

  def attributes_to_duplicate = super.merge(organization:, link:)
end
