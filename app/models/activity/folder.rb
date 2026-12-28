# The folder of an activity in the shared drive of the board, such as "2027.03 Calçotada". It is made once, and
# gets another name when the activity gets another name or month.
class Activity::Folder < ApplicationRecord
  self.table_name = "activity_folders"

  include Claimable

  YEAR = /[\s,]*#{Activity::Duplication::YEAR}/

  belongs_to :activity, optional: true
  has_many :photo_uploads, dependent: :restrict_with_exception

  # Without the keys they wait, and nothing has failed.
  scope :due, -> { GoogleDriveGateway.ready?(part: nil) ? pending.where(due_at: ..Time.current) : none }

  class << self
    def of(activity) = find_by(activity:) || create_or_find_by!(activity:) { it.test_data = activity.test_data }

    # Every minute it looks for what has no folder yet, or has one with another name, so that nobody has to say what
    # changed.
    def carry_out_unfinished
      follow_activities if GoogleDriveGateway.ready?(part: nil)
      super
    end

    def name_for(activity)
      name = activity.name&.gsub(YEAR, "")&.squish.presence || activity.name
      "#{format("%d.%02d", activity.starts_at.year, activity.starts_at.month)} #{name.tr("/", "-")}" if name
    end

    private

    def follow_activities
      coming = Activity.where(kind_name: Activity::Kind.names(&:folder?)).upcoming.not_cancelled
      coming.where.missing(:drive_folder).includes(:current_editions).find_each { of it if name_for it }
      done.where(activity: coming).includes(activity: :current_editions).find_each { |folder| folder.start_again unless [nil, folder.name].include? name_for(folder.activity) }
    end
  end

  def start_again = self.class.where(id:).start_again
  def finish!(**) = super(drive_id:, name:, **)

  private

  def work
    return unless activity && (wanted = self.class.name_for(activity))

    drive = GoogleDriveGateway.current(part: nil)
    if drive_id
      drive.rename drive_id, wanted unless name == wanted
    else
      # An answer that was lost can have made it.
      mark = "folder-#{id}"
      self.drive_id = (drive.find(mark:, folder: drive.activities_folder) || drive.create_folder(name: wanted, parent: drive.activities_folder, mark:)).id
    end
    self.name = wanted
  end
end
