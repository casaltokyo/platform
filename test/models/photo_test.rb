require "test_helper"
require "support/sample_photos"

class PhotoTest < ActiveSupport::TestCase
  include SamplePhotos

  setup { without_other_photos }

  test "the sizes are made in the background and are public, and the original stays private" do
    photo = new_photo draw(3000, 2000)
    assert_empty photo.web_versions
    assert_enqueued_with job: PhotoProcessingJob, args: [photo]

    2.times { perform_enqueued_jobs }

    photo.reload
    assert photo.done?
    assert_equal({"thumbnail" => [400, 267], "medium" => [800, 533], "large" => [1480, 987], "full" => [2280, 1520], "social" => [1200, 630]}, sizes_of(photo))
    assert_equal %w[image/webp image/webp image/webp image/webp image/jpeg], photo.web_versions.sort_by(&:id).map { it.file.content_type }
    assert_equal [photo.original.key, *keys_of(photo)].sort, Fake::R2Gateway.files.keys.sort
    assert_equal "test", photo.original.blob.service_name
    assert_equal [3000, 2000], [photo.width, photo.height]
  end

  test "a small picture is never enlarged for a page" do
    assert_equal({"thumbnail" => [400, 200], "medium" => [600, 300], "social" => [1200, 630]}, sizes_of(ready_photo(draw(600, 300))))
  end

  test "a long picture gets every size, in one that WebP can hold" do
    photo = ready_photo(draw(300, 20_000, ending: ".png"))

    assert_equal [18, 1200], sizes_of(photo)["thumbnail"]
    assert_operator sizes_of(photo).values.flatten.max, :<=, 6840
  end

  test "a picture for social networks shows a poster whole and fills the frame with a wide one" do
    poster, wide = [draw(1000, 1400), draw(1600, 900)].map { picture_of ready_photo(it).web_versions.find(&:social?) }

    assert_operator poster.getpoint(5, 300).min, :>, 250
    assert_colour :blue, poster.getpoint(600, 10)
    assert_colour :green, wide.getpoint(5, 300)
  end

  test "what is transparent in a poster is white for social networks" do
    path = in_file("clear.png") { Vips::Image.black(1000, 1400, bands: 4).copy(interpretation: :srgb).write_to_file it }

    assert_operator picture_of(ready_photo(path).web_versions.find(&:social?)).getpoint(600, 300).min, :>, 250
  end

  test "a WebP picture is taken" do
    photo = ready_photo(draw(600, 400, ending: ".webp"))

    assert_equal ["image/webp", 600], [photo.original.content_type, photo.address(:medium) && photo.page_versions.last.width]
  end

  test "a photo is shown when all its sizes are on the disk, also while R2 is down" do
    Fake::R2Gateway.fail_with ApplicationGateway::Refused.new("No")
    photo = new_photo
    assert_equal [true, [], nil, nil], [photo.waiting?, photo.page_versions, photo.address(:thumbnail), photo.address(:social)]
    assert_empty Photo.settled

    perform_enqueued_jobs
    photo.reload

    assert_equal [false, 1], [photo.waiting?, photo.page_versions.size]
    assert keys_of(photo).all? { on_disk it }
    assert photo.address(:social)
    assert_equal [photo], Photo.settled
    assert_equal ["StoredFile/copy"], Incident.unsolved.pluck(:key)
  end

  test "a photo that failed stays chosen, and shows nothing" do
    photo = new_photo
    photo.update! state: "failed"

    assert_equal [photo], Photo.chosen([photo.id])
    assert_empty photo.page_versions
  end

  test "a photo with a position has none in any size, and keeps its colour profile" do
    path = draw(1000, 700, position: true, profile: "p3")
    assert_includes Vips::Image.new_from_file(path).get_fields, "exif-ifd3-GPSLatitude"

    versions = ready_photo(path).web_versions

    assert_equal 4, versions.size
    versions.each do |version|
      fields = picture_of(version).get_fields
      assert_empty fields.grep(/exif|xmp|iptc|gps/i), version.name
      assert_includes fields, "icc-profile-data", version.name
    end
  end

  test "an iPhone picture is shown the right way up" do
    heic = ready_photo(file_fixture("iphone.heic").to_s)
    jpeg = ready_photo(draw(240, 320, orientation: 6))

    assert_equal "image/heic", heic.original.content_type
    [heic, jpeg].each do |photo|
      picture = picture_of photo.web_versions.find(&:thumbnail?)
      assert_equal [240, 320], [photo.width, photo.height]
      assert_equal [240, 320], picture.size
      assert_colour :blue, picture.getpoint(20, 10)
      assert_colour :green, picture.getpoint(20, 310)
    end
  end

  test "a poster in the colours of a printer gets those of a screen" do
    photo = ready_photo(draw(600, 400, profile: "cmyk"))

    picture = picture_of photo.web_versions.find(&:medium?)
    assert_equal :srgb, picture.interpretation
    assert_colour :blue, picture.getpoint(20, 10)
    assert_colour :green, picture.getpoint(20, 390)
  end

  test "a picture without colours works" do
    path = in_file("grey.png") { (Vips::Image.black(500, 300) + 128).cast(:uchar).copy(interpretation: :"b-w").write_to_file it }

    assert_in_delta 128, picture_of(ready_photo(path).web_versions.find(&:thumbnail?)).getpoint(5, 5).first, 3
  end

  test "what is in the file decides, and not its name" do
    assert_equal "image/jpeg", new_photo(draw(60, 40).then { |path| in_file("photo.nef") { FileUtils.cp path, it } }).original.content_type
    assert_refused(/HEIC/, with_ending(".jpg", "<svg xmlns='http://www.w3.org/2000/svg'></svg>"))
    assert_refused(/HEIC/, with_ending(".png", "<!DOCTYPE html><script>alert(1)</script>"))
    assert_refused(/HEIC/, with_ending(".jpg", "%PDF-1.4"))
  end

  test "a RAW file of a camera is refused with what to do" do
    raw = "MM\x00*\x00\x00\x00\x08".b + "NIKON CORPORATION" + "\x00".b * 100

    assert_refused(/RAW.*Exporta'l com a JPEG/, with_ending(".NEF", raw))
    assert_refused(/RAW/, with_ending(".jpg", raw))
  end

  test "a file that is too heavy is refused" do
    path = draw(60, 40)
    File.truncate path, Photo::Arrival::MOST_BYTES + 1

    assert_refused(/40 MB/, path)
  end

  test "a small file with too many pixels is refused before they are unfolded" do
    path = in_file("bomb.png") { Vips::Image.black(10_000, 5_001).write_to_file it, compression: 9 }
    assert_operator File.size(path), :<, 200.kilobytes

    assert_refused(/50 megapíxels/, path)
    assert new_photo(in_file("limit.png") { Vips::Image.black(10_000, 5_000).write_to_file it }).persisted?
  end

  test "a broken picture is refused" do
    assert_refused(/malmesa/, with_ending(".jpg", "\xFF\xD8\xFF\xE0".b + "nothing"))
  end

  test "a picture that is cut short gets no sizes, and is not shown with a part missing" do
    {".jpg" => 0.5, ".png" => 0.9}.each do |ending, part|
      whole = File.binread(draw(900, 600, ending:))
      photo = new_photo with_ending(ending, whole.byteslice(0, (whole.bytesize * part).to_i))
      photo.carry_out

      assert_equal [1, "pending"], [photo.attempts, photo.state], ending
      assert_empty photo.web_versions.reload
    end
  end

  test "a photo deleted while its sizes are being made has none left when the job ends" do
    photo = new_photo draw(900, 600)
    clear_enqueued_jobs
    after_size "medium" do
      Photo.find(photo.id).destroy!
    end

    photo.carry_out
    perform_enqueued_jobs

    assert_not Photo.exists?(photo.id)
    assert_empty Photo::WebVersion.all
    assert_empty Fake::R2Gateway.files
    assert_empty StoredFile.where(removed_at: nil)
    assert_equal 2, @made.size
    assert_empty @made.select { on_disk it }
  end

  test "a deleted photo leaves the disk and R2, original included" do
    photo = ready_photo
    keys = keys_of(photo)
    original = photo.original.service.path_for(photo.original.key)
    assert_equal 2, keys.count { on_disk it }

    perform_enqueued_jobs { photo.destroy! }

    assert_empty keys.select { on_disk it }
    assert_empty Fake::R2Gateway.files
    assert_not File.exist?(original)
  end

  test "a size that another process made meanwhile does not stop a deletion" do
    photo = new_photo
    assert_empty photo.web_versions.to_a
    Photo.find(photo.id).carry_out

    assert photo.destroy!
  end

  test "a photo that arrived meanwhile does not stop the deletion of its album" do
    album = albums(:castanyada)
    assert_empty album.photos.to_a
    new_photo album: Album.find(album.id)

    assert album.destroy!
  end

  test "a second try starts anew" do
    photo = new_photo draw(900, 600)
    clear_enqueued_jobs
    after_size("medium") { raise "Out of memory" }
    photo.carry_out
    assert photo.pending?
    first = keys_of(photo)
    assert_equal 2, first.size

    travel 2.minutes
    perform_enqueued_jobs { UnfinishedWorkJob.perform_now }

    assert_equal %w[full large medium social thumbnail].intersection(sizes_of(photo.reload).keys), %w[large medium social thumbnail]
    assert_empty first & Fake::R2Gateway.files.keys
  end

  test "one picture at a time" do
    jobs = Array.new(2) { PhotoProcessingJob.new(new_photo) }
    assert_equal 1, jobs.first.concurrency_limit
    assert_equal 1, jobs.map(&:concurrency_key).uniq.size

    clear_enqueued_jobs
    Photo.first.claim
    assert_no_enqueued_jobs { Photo.carry_out_unfinished }
    Photo.first.finish
    assert_enqueued_jobs(1, only: PhotoProcessingJob) { Photo.carry_out_unfinished }

    # The worker of the second one dies.
    Photo.pending.first.claim
    new_photo
    clear_enqueued_jobs
    assert_no_enqueued_jobs { Photo.carry_out_unfinished }
    travel Claimable::ABANDONED_AFTER + 1.second
    assert_enqueued_jobs(2, only: PhotoProcessingJob) { Photo.carry_out_unfinished }
  end

  test "a photo held back has nothing public and is not offered until it is released" do
    photo = ready_photo(held_at: Time.current)
    perform_enqueued_jobs { UnfinishedWorkJob.perform_now }

    assert_equal [photo], Photo.held
    assert_empty photo.web_versions
    assert_empty Photo.choosable
    assert_empty Photo.chosen([photo.id])

    perform_enqueued_jobs { photo.release }

    assert_equal 2, photo.web_versions.reload.size
    assert_equal [photo], Photo.chosen([photo.id])
  end

  test "a photo that may be public already is not held back" do
    assert_raises(ArgumentError) { ready_photo.update! held_at: Time.current }
  end

  test "chosen photos come in the order of the picker" do
    photos = Array.new(3) { new_photo }
    ids = photos.map(&:id).rotate

    assert_equal ids, Photo.chosen(["", *ids, "gone"]).map(&:id)
    assert_empty Photo.chosen(nil)
  end

  test "a file that no record has is swept after a day" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("a"), filename: "a.txt")
    RetentionJob.perform_now
    assert ActiveStorage::Blob.exists?(blob.id)

    travel 25.hours
    RetentionJob.perform_now
    assert_not ActiveStorage::Blob.exists?(blob.id)
    assert ActiveStorage::Blob.exists?(active_storage_blobs(:picture).id)
  end

  private

  def sizes_of(photo) = photo.web_versions.to_h { [it.name, [it.width, it.height]] }

  def assert_refused(reason, path)
    photo = albums(:castanyada).photos.create(picture: upload(path))
    assert_not photo.persisted?
    assert_match reason, photo.errors.full_messages.sole
  end

  # By the strongest of the three, because a printer cannot print every colour.
  def assert_colour(name, colour) = assert_equal(name, %i[red green blue][colour.first(3).each_with_index.max.last], colour.inspect)

  # The block runs once, right after this size is written.
  def after_size(name)
    @made = []
    ran = false
    callback = lambda do |*, payload|
      @made << payload[:key]
      next if ran || @made.size < {"thumbnail" => 1, "medium" => 2}.fetch(name)
      ran = true
      yield
    end
    @subscription = ActiveSupport::Notifications.subscribe("service_upload.active_storage", callback)
  end

  teardown { ActiveSupport::Notifications.unsubscribe @subscription if @subscription }
end
