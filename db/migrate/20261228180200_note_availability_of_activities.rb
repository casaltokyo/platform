# The column began as "places" for all of them, and with one place, or only products that are sold out, it is not so.
class NoteAvailabilityOfActivities < ActiveRecord::Migration[8.1]
  def up
    Activity.reset_column_information
    Activity.where.not(ends_at: ..Time.current).find_each { |activity| activity.transaction { activity.lock!.follow_bookings } }
  end

  def down
  end
end
