# Two activities that can be one: activity was created here, and old came from the old site. A member says whether they
# are, and what they said that is not stays, so that a later import does not ask again.
class ActivityPair < ApplicationRecord
  belongs_to :activity
  belongs_to :old, class_name: "Activity"
  belongs_to :apart_by, class_name: "Member", optional: true

  scope :waiting, -> { where(apart_at: nil) }

  class << self
    def look_for
      from_there = Activity.where(id: of_source("wix"))
      in_sheet = of_source(CalendarRow::SOURCE).pluck(:record_id).to_set
      Activity.dated.where.not(id: of_source("wix")).includes(:current_editions).find_each do |activity|
        # Two lines of the sheet are two activities.
        candidates = activity.likeness.among(from_there).reject { in_sheet.include?(it.activity.id) && in_sheet.include?(activity.id) }
        candidates.each { create_or_find_by! activity:, old: it.activity }
      end
    end

    private

    def of_source(source) = ImportedRecord.where(source:, record_type: "Activity").where.not(record_id: nil).select(:record_id)
  end

  # False, with an error, when both have something of which there can be only one.
  def join
    joining = Activity::Joining.new(activity, old)
    joining.call || (errors.add(:base, :both_worked_on) && false)
  end

  def keep_apart(by:) = update!(apart_at: Time.current, apart_by: by)

  def candidates = activity.likeness.among(Activity.where(id: old_id)).presence || [Activity::Likeness::Candidate.new(activity: old, certain: false)]
end
