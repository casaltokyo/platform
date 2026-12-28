# The link with which those who came to an activity send their photos. A member makes it, for one activity.
module Activity::PhotoSending
  extend ActiveSupport::Concern

  LINK_TASK = "photo_sending"
  OPEN_FOR = 30.days

  included do
    has_one :drive_folder, class_name: "Activity::Folder", dependent: :nullify

    after_save -> { photo_links.update_all expires_at: photo_link_ends_at }, if: -> { saved_change_to_ends_at? && ends_at }
  end

  def photo_links = personal_links.usable.where(task: LINK_TASK).order(:id)
  def photo_link = photo_links.first

  def open_photo_link(by:)
    with_lock do
      photo_link || personal_links.create!(task: LINK_TASK, person: I18n.t("gestio.photo_links.everybody", locale: :ca), added_by: by,
        expires_at: photo_link_ends_at, test_data:)
    end
  end

  private

  def photo_link_ends_at = ([ends_at, Time.current].max + OPEN_FOR).end_of_day
end
