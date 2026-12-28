# A photo that somebody sent with the link of an activity. It is held back until a member has looked at it, and then
# its work puts a copy in the folder of the activity in Drive. When the photo is deleted, the copy goes too.
class PhotoUpload < ApplicationRecord
  include Claimable

  self.one_at_a_time = true

  # For each link, from everybody together.
  MOST_PHOTOS = 300
  MOST_BYTES = 3.gigabytes

  belongs_to :photo_sender
  belongs_to :photo, optional: true
  belongs_to :folder, class_name: "Activity::Folder"

  scope :due, -> {
    next none unless GoogleDriveGateway.ready?(part: nil)

    pending.where(due_at: ..Time.current, folder: Activity::Folder.where.not(drive_id: nil)).and(where(photo: nil).or(where.not(photo: Photo.held)))
  }
  scope :with_link, ->(link) { where(photo_sender: PhotoSender.where(personal_link: link)) }

  class << self
    # Gives the photo, with the reason in its errors when it was not accepted.
    def receive(picture, from:)
      # The album is begun only for a photo that is accepted.
      photo = Photo.new(album: from.activity.album || Album.new, picture:, held_at: Time.current, test_data: from.test_data || from.activity.test_data)
      return photo unless photo.valid?

      kept = sent_before(photo, from)
      return kept || photo if kept || !room_for?(photo, from)

      # Before the transaction, because it takes a second.
      photo.make_preview
      save photo, from
    rescue Vips::Error
      photo.tap { it.errors.add :base, I18n.t("photos.refusals.broken", name: picture.original_filename) }
    end

    # What a member has not looked at does not leave.
    def waiting_for_keys?(activity) = !GoogleDriveGateway.ready?(part: nil) && pending.joins(:photo).merge(Photo.choosable).exists?(folder: activity.drive_folder)

    private

    # A phone whose answer was lost sends the same one again, also when the link is full by now. Two of it would not
    # do: whoever refused one of them would delete both.
    def sent_before(photo, from) = Photo.same_picture_as_file(photo.original.blob).find_by(id: from.photo_uploads.select(:photo_id))

    # Gives the photo that is kept.
    def save(photo, from)
      transaction do
        # The lock of the link counts those that arrive at once one by one.
        from.personal_link.lock!
        kept = sent_before(photo, from)
        if kept || !room_for?(photo, from)
          photo.preview.blob.purge_later
          next kept || photo
        end

        photo.update! album: from.activity.begin_gallery
        create! photo:, photo_sender: from, folder: Activity::Folder.of(from.activity), byte_size: photo.original.blob.byte_size, test_data: photo.test_data
        tell_board from.activity
        photo
      end
    end

    def room_for?(photo, from)
      sent = with_link(from.personal_link)
      return true if sent.count < MOST_PHOTOS && sent.sum(:byte_size) + photo.original.blob.byte_size <= MOST_BYTES

      photo.errors.add :base, I18n.t("open.photo_uploads.full")
      false
    end

    def tell_board(activity)
      # One that could not leave in time, because Discord was off, stays pending and is never sent.
      return if activity.board_notices.pending.exists?(kind: "photos_sent", due_at: BoardNotice::SENT_WITHIN.ago..)

      activity.board_notices.create! kind: "photos_sent", due_at: 1.hour.from_now
    end
  end

  def carry_out_later = (PhotoCopyJob.perform_later(self) unless photo&.held_at)

  # The copy stays in Drive until it has been looked for there.
  def photo_gone
    return destroy! if claimed_at.nil?

    update! photo: nil
    # The worker that is sending the copy now looks again when it ends. Nobody else could see yet what it sends.
    remove_copy unless in_progress?
  end

  def finish!(**)
    transaction do
      super(drive_id:, **)
      next if photo_id

      @photo_was_gone ? destroy! : remove_copy
    end
  end

  private

  def remove_copy
    self.class.where(id:).start_again
    ActiveRecord.after_all_transactions_commit { reload.carry_out_later }
  end

  def work
    @photo_was_gone = photo.nil?
    drive = GoogleDriveGateway.current(part: nil)
    there = drive_id || drive.find(mark:, folder: folder.drive_id)&.id
    if photo
      self.drive_id = there || copy_to(drive).id
    elsif there
      drive.remove there
    end
  rescue GoogleDriveGateway::NotThere => error
    raise unless photo

    folder.make_again
    raise GoogleDriveGateway::Unavailable, error.message
  end

  def mark = "photo-#{id}"

  # A JPEG, which everybody can open, without the position that the phone wrote.
  def copy_to(drive)
    photo.original.open do |original|
      drive.upload StringIO.new(Photo::Copy.of(original.path)), name: "#{photo.original.filename.base}.jpg", content_type: "image/jpeg", folder: folder.drive_id, mark:
    end
  end
end
