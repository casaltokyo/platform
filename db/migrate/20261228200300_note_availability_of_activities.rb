# The default "places" is wrong for an activity with a single place, or that sells only products that ran out.
class NoteAvailabilityOfActivities < ActiveRecord::Migration[8.1]
  def up
    Activity.reset_column_information
    Activity.where.not(ends_at: ..Time.current).find_each { |activity| activity.transaction { activity.lock!.note_availability } }
  end

  def down
  end
end
