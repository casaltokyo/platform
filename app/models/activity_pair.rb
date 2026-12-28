# Two activities that can be one: activity was created here, and old came from the old site. A member says whether they
# are, and what they said that is not stays, so that a later import does not ask again.
class ActivityPair < ApplicationRecord
  belongs_to :activity
  belongs_to :old, class_name: "Activity"
  belongs_to :apart_by, class_name: "Member", optional: true

  scope :undecided, -> { where(apart_at: nil) }
  # Two lines of the sheet are two activities, also when a member matched the lines after the pair was found.
  scope :waiting, -> { undecided.where.not(activity_id: in_sheet, old_id: in_sheet) }

  delegate :name, :starts_at, to: :activity

  class << self
    def in_sheet = ImportedRecord.where(source: CalendarRow::SOURCE).activity_ids

    def look_for
      from_there = Activity.where(id: ImportedRecord.wix.activity_ids)
      lines = in_sheet.pluck(:record_id).to_set
      Activity.dated.where.not(id: ImportedRecord.wix.activity_ids).includes(:current_editions).find_each do |activity|
        candidates = activity.likeness.among(from_there).reject { lines.include?(it.activity.id) && lines.include?(activity.id) }
        candidates.each { create_or_find_by! activity:, old: it.activity }
      end
    end
  end

  # False, with an error, when both have something of which there can be only one.
  def join
    joining = Activity::Joining.new(activity, old)
    joining.call || (errors.add(:base, :both_worked_on) && false)
  end

  def keep_apart(by:) = update!(apart_at: Time.current, apart_by: by)

  def candidates = activity.likeness.among(Activity.where(id: old_id)).presence || [Activity::Likeness::Candidate.new(activity: old, certain: false)]
end
