# An activity of the calendar sheet of the board that can be one that is here already. It waits until a member says
# which one it is, or that it is another.
class CalendarRow < ApplicationRecord
  SOURCE = "calendar"
  # What a later import reads again.
  READ = %w[kind_name series_name ends_at starts_at cancelled settings_digest notes]

  # Every one: what a member has decided is not kept here.
  scope :waiting, -> { all }

  normalizes :name, :series_name, with: -> { it.squish.presence }

  validates :name, presence: true, length: {maximum: Edition::LONGEST_TITLE}
  validates :series_name, length: {maximum: 100}
  validates :kind_name, inclusion: Activity::Kind.names(&:dated?)

  # The day and the name are all that a sheet has to tell one from another.
  def identify(unsure:)
    self.outside_id = [starts_at.to_date.iso8601, Contact.fold(name)].join(" ")
    self.settings_digest = Digest::SHA256.hexdigest([starts_at, ends_at, cancelled, unsure].to_json)
  end

  def likeness = Activity::Likeness.new([name], starts_at, kind_name:)

  # Those that another line of the sheet has are not this one.
  def candidates
    likeness.among Activity.where.not(id: ImportedRecord.where(source: SOURCE).activity_ids)
  end

  def when_in_words = I18n.l(starts_at.to_date, format: :long, locale: :ca)

  # It is that one: the activity stays as it is, and gets from the sheet what only the sheet knows. False when that
  # one belongs to another line by now.
  def join(activity)
    with_lock do
      activity.lock!
      next false unless candidates.any? { it.activity == activity }

      activity.series ||= series
      take_kind activity
      activity.save!
      keep activity, notes: notes&.select { it["reason"] == "date_unsure" }.presence
      destroy!
    end && true
  end

  def become_activity
    transaction do
      Activity.create!(kind_name:, starts_at:, ends_at:, series:, test_data:, cancelled_at: (Time.current if cancelled)).tap do |activity|
        activity.save_draft "ca", seen: nil, by: nil, title: name, blocks: [{kind: "text"}]
        activity.give_address if activity.has_page?
        keep activity, notes: notes
        destroy! if persisted?
      end
    end
  end

  private

  def series = series_name && Series.create_with(test_data:).find_or_create_by!(name: series_name)

  # The old site only knew which ones had a price. A kind that what is public does not allow is left.
  def take_kind(activity)
    before = activity.kind_name
    activity.kind_name = kind_name
    activity.kind_name = before if activity.invalid?
  end

  # Its language makes it one of those that the page of the old site lists.
  def keep(activity, notes:)
    ImportedRecord.create! source: SOURCE, outside_id:, record: activity, language: "ca", settings_digest:, notes:, test_data:
  end
end
