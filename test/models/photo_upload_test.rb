require "test_helper"
require "support/sent_photos"

class PhotoUploadTest < ActiveSupport::TestCase
  include SentPhotos

  setup do
    @walk = activities(:walk)
    with_original photos(:path)
    @album = albums(:passejada)
  end

  test "a photo from an iPhone waits with the name of who sent it, and its copy has no position" do
    photo = send_photo(file_fixture("iphone.heic").to_s, name: "IMG_1234.HEIC")
    assert_predicate photo, :persisted?
    assert_equal [@album, "Pau Inventat"], [photo.album, photo.photo_upload.photo_sender.name]
    assert photo.held_at
    every_minute
    assert_empty photo.web_versions
    assert_not_includes in_drive, "IMG_1234.jpg"

    look_through photo
    perform_enqueued_jobs
    every_minute
    assert_predicate photo.reload, :ready?
    file = Fake::GoogleDriveGateway.files.find { it[:entry].name == "IMG_1234.jpg" }
    assert_equal @walk.drive_folder.drive_id, file[:folder]
    assert_equal photo.width, picture(file).width
  end

  test "neither the copy nor the sizes for the web say where the photo was taken" do
    path = draw(300, 200, position: true)
    assert_includes Vips::Image.new_from_file(path).get_fields, "exif-ifd3-GPSLatitude"
    photo = send_photo(path)
    preview = Vips::Image.new_from_buffer(photo.preview.download, "")
    look_through photo
    perform_enqueued_jobs
    every_minute

    copy = Fake::GoogleDriveGateway.files.find { it[:entry].content_type == "image/jpeg" }
    pictures = [preview, picture(copy), *photo.reload.web_versions.map { picture_of it }]
    assert_operator pictures.size, :>, 2
    pictures.each { assert_empty it.get_fields.grep(/exif|gps|xmp/i) }
  end

  test "whoever sent a photo is not credited until a member says so, and nor is the photographer of the others" do
    photo = send_photo
    look_through photo
    perform_enqueued_jobs { @album.pick [photo.id], offered: [photo.id], photographer: "Dolors Prova" }
    assert_equal "Casal Català Tokyo", photo.reload.mark

    perform_enqueued_jobs { photo.update! photographer: "Pau Inventat" }
    assert_equal "Foto: Pau Inventat", photo.reload.mark
  end

  test "a link takes so many photos and so many bytes, from everybody together" do
    first, second = sender("Pau Inventat"), sender("Nil Inventat")
    stub_const(PhotoUpload, :MOST_PHOTOS, 1) do
      assert_predicate send_photo(from: first), :persisted?
      assert_full send_photo(from: second)
    end
    stub_const(PhotoUpload, :MOST_BYTES, PhotoUpload.sum(:byte_size) + 10) { assert_full send_photo(from: second) }
    assert_predicate send_photo(from: second), :persisted?
  end

  test "a file that is no photo, or is cut short, is refused with a reason" do
    whole = draw(600, 400)
    cut = in_file("cut.jpg") { |path| File.binwrite path, File.binread(whole).then { it.first(it.size / 2) } }
    [with_ending(".jpg", "%PDF-1.4"), cut].each do |path|
      photo = send_photo(path)
      assert_not photo.persisted?
      assert_predicate photo.errors, :any?
    end
    assert_empty PhotoUpload.all
  end

  test "an album is begun for the first photo that is accepted, and for none that is refused" do
    dinner = activities(:dinner)
    from = sender(activity: dinner)
    assert_no_difference(-> { Album.count }) { send_photo(with_ending(".jpg", "%PDF-1.4"), from:) }
    assert_equal send_photo(from:).album, dinner.reload.album
  end

  test "without the key of Google the photo works and its copy waits, and leaves when there is one" do
    photo = send_photo
    on_the_server(google_service_account: "{}") { assert_not PhotoUpload.waiting_for_keys?(@walk.reload) }
    look_through photo
    photo.photo_upload.folder.update_columns drive_id: "folder"
    on_the_server(google_service_account: "{}") do
      photo.photo_upload.carry_out
      PhotoUpload.carry_out_unfinished
      assert PhotoUpload.waiting_for_keys?(@walk.reload)
    end
    assert_equal ["pending", 0], photo.photo_upload.reload.then { [it.state, it.attempts] }
    every_minute
    assert_predicate photo.photo_upload.reload, :done?
    assert_not PhotoUpload.waiting_for_keys?(@walk)
  end

  test "a copy whose answer was lost is not sent twice" do
    photo = send_photo
    look_through photo
    every_minute
    photo.photo_upload.update_columns drive_id: nil, state: "pending", due_at: 1.minute.ago
    every_minute
    assert_equal 1, drive_calls.count(:upload)
    assert photo.photo_upload.reload.drive_id
  end

  test "a photo that goes takes its copy in Drive with it, and one that never left leaves nothing" do
    from = sender
    kept, refused = send_photo(from:), send_photo(draw(80, 40), from:)
    @album.look_through shown: [kept.id, refused.id], refused: [refused.id]
    every_minute
    assert_equal 1, PhotoUpload.count
    assert_equal 1, drive_calls.count(:upload)

    PhotoRemoval.carry_out kept.reload, by: members(:anna)
    every_minute
    assert_empty Fake::GoogleDriveGateway.files.select { it[:entry].content_type == "image/jpeg" }
    assert_empty PhotoUpload.all

    travel 32.days
    PhotoSender.forget_old
    assert_empty PhotoSender.all
  end

  test "a photo that goes while its copy is on the way takes the copy with it" do
    photo = send_photo
    look_through photo
    perform_enqueued_jobs { Activity::Folder.carry_out_unfinished }
    copies = -> { Fake::GoogleDriveGateway.files.select { it[:entry].content_type == "image/jpeg" } }
    upload = photo.photo_upload.reload
    upload.define_singleton_method(:copy_to) do |drive|
      Photo.find(photo_id).destroy!
      # Whoever looks for the copy now does not find it yet.
      PhotoUpload.find(id).carry_out
      drive.upload StringIO.new("bytes"), name: "a.jpg", content_type: "image/jpeg", folder: folder.drive_id, mark:
    end
    upload.carry_out
    assert_equal 1, copies.call.size
    every_minute
    assert_empty copies.call
    assert_empty PhotoUpload.all
  end

  test "a copy that somebody moved out of our sight in Drive leaves an incident, because the photo had to go" do
    photo = send_photo
    look_through photo
    every_minute
    PhotoRemoval.carry_out photo.reload, by: members(:anna)
    Fake::GoogleDriveGateway.files = []
    PhotoUpload.carry_out_unfinished
    perform_enqueued_jobs
    assert_predicate PhotoUpload.sole, :failed?
    assert_equal "photo_upload", PhotoUpload.sole.incidents.sole.kind
  end

  test "a folder that somebody deleted in Drive is made again for the next copy" do
    first = send_photo
    look_through first
    every_minute
    folder = @walk.reload.drive_folder
    before = folder.drive_id
    Fake::GoogleDriveGateway.files = []

    second = send_photo(draw(80, 40))
    look_through second
    Fake::GoogleDriveGateway.fail_with GoogleDriveGateway::NotThere.new("www.googleapis.com: 404")
    second.photo_upload.reload.carry_out
    Fake::GoogleDriveGateway.fail_with nil
    assert_nil folder.reload.drive_id
    travel 2.minutes
    every_minute
    assert_not_equal before, folder.reload.drive_id
    assert_predicate second.photo_upload.reload, :done?
    assert_equal [folder.drive_id], Fake::GoogleDriveGateway.files.select { it[:entry].content_type == "image/jpeg" }.pluck(:folder)
    assert_empty Incident.all
  end

  test "a copy that is asked for again still goes with its photo" do
    photo = send_photo
    look_through photo
    every_minute
    PhotoUpload.where(photo:).start_again
    photo.reload.destroy!
    every_minute
    assert_equal 1, drive_calls.count(:remove)
    assert_empty PhotoUpload.all
  end

  test "one copy at a time, and none is asked for while a photo is held back" do
    from = sender
    assert_no_enqueued_jobs(only: PhotoCopyJob) { 2.times { |number| send_photo draw(60 + number, 40), from: } }
    uploads = PhotoUpload.order(:id).to_a
    jobs = uploads.map { PhotoCopyJob.new it }
    assert_equal [1, 1], [jobs.first.concurrency_limit, jobs.map(&:concurrency_key).uniq.size]

    uploads.first.folder.update_columns drive_id: "folder"
    assert_enqueued_jobs(2, only: PhotoCopyJob) { @album.look_through shown: uploads.map(&:photo_id), refused: [] }
    assert uploads.first.claim
    assert_no_enqueued_jobs(only: PhotoCopyJob) { PhotoUpload.carry_out_unfinished }
  end

  test "a photo that somebody sends twice is kept once" do
    path, from = draw(90, 60), sender
    first, again = send_photo(path, from:), send_photo(path, from:)
    assert_predicate again, :persisted?
    assert_equal [first, 1], [again, PhotoUpload.count]
    stub_const(PhotoUpload, :MOST_PHOTOS, 1) { assert_equal first, send_photo(path, from:) }

    look_through first
    assert_equal first, send_photo(path, from:)
    assert_nil first.reload.held_at
  end

  test "the copy of a photo that was taken on its side is upright" do
    look_through send_photo(draw(240, 320, orientation: 6))
    every_minute
    copy = picture(Fake::GoogleDriveGateway.files.find { it[:entry].content_type == "image/jpeg" })
    assert_equal [240, 320], copy.size
    assert_equal 2, copy.getpoint(20, 10).each_with_index.max.last
  end

  test "the link is open until a month after the activity, also when that moves" do
    chestnuts = activities(:chestnuts)
    link = chestnuts.open_photo_link(by: members(:anna))
    assert_equal (chestnuts.ends_at + 30.days).to_date, link.expires_at.to_date
    chestnuts.update! starts_at: chestnuts.starts_at + 1.week, ends_at: chestnuts.ends_at + 1.week
    assert_equal (chestnuts.ends_at + 30.days).to_date, link.reload.expires_at.to_date
  end

  test "who sent nothing is forgotten when the link has ended, and not before" do
    nobody, somebody = sender("Nil Inventat"), sender
    [nobody, somebody].each { |person| Consent.give(person, asked = Consent.missing(:data_abroad), answer: Consent.read_in(asked), form: "photos") }
    send_photo(from: somebody)
    travel 8.days
    PhotoSender.forget_old
    assert_equal [nobody, somebody].sort_by(&:id), PhotoSender.order(:id).to_a
    @walk.photo_link.cancel by: members(:anna)
    PhotoSender.forget_old
    assert_equal [somebody], PhotoSender.all.to_a
    assert_equal [somebody], Consent.where(form: "photos").map(&:photo_sender)
  end

  test "a notice that was too old to leave does not silence the next ones" do
    from = sender
    send_photo(from:)
    travel 3.days
    send_photo(draw(80, 40), from:)
    assert_equal 2, BoardNotice.where(kind: "photos_sent").count
  end

  test "the board hears once of the photos that arrive together" do
    from = sender
    2.times { |number| send_photo draw(60 + number, 40), from: }
    notice = BoardNotice.where(kind: "photos_sent").sole
    assert_operator notice.due_at, :>, 50.minutes.from_now
    assert_includes notice.message.to_json, "2 fotos"
    assert_not_includes notice.message.to_json, "Pau"
  end

  test "who sent a photo is encrypted, and no public page can show it" do
    from = sender
    assert_not_includes PhotoSender.connection.select_value("SELECT name FROM photo_senders"), "Pau"
    assert_equal [:id], PhotoSender.attributes_for_inspect
    assert Assistant.off_limits?(PhotoSender)
    assert_includes from.class, Sensitive
  end

  test "an activity that is deleted leaves the photos that were sent" do
    photo = send_photo
    @walk.recap&.destroy
    @walk.destroy!
    assert_equal "Pau Inventat", Photo.find(photo.id).photo_upload.photo_sender.name
  end

  private

  # What runs each minute: the folder first, and then the copies.
  def every_minute = 2.times { perform_enqueued_jobs { [Activity::Folder, PhotoUpload].each(&:carry_out_unfinished) } }

  def look_through(photo) = @album.look_through(shown: [photo.id], refused: [])
  def picture(file) = Vips::Image.new_from_buffer(file[:content], "")

  def assert_full(photo)
    assert_not photo.persisted?
    assert_match(/més fotos/, photo.errors.full_messages.to_sentence)
  end
end
