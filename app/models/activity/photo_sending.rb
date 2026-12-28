# The link with which those who came to an activity send their photos. A member makes it, for one activity.
module Activity::PhotoSending
  extend ActiveSupport::Concern

  LINK_TASK = "photo_sending"
  OPEN_FOR = 30.days

  included do
    has_one :drive_folder, class_name: "Activity::Folder", dependent: :nullify
  end

  def photo_link = personal_links.usable.where(task: LINK_TASK).order(:id).first

  # The one that is open, or a new one.
  def open_photo_link(by:)
    with_lock do
      photo_link || personal_links.create!(task: LINK_TASK, person: I18n.t("gestio.photo_links.everybody", locale: :ca), added_by: by,
        expires_at: ([ends_at, Time.current].max + OPEN_FOR).end_of_day, test_data:)
    end
  end
end
