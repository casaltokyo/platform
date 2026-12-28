# Draws pictures and makes photos of them.
module SamplePhotos
  include ActiveJob::TestHelper

  def after_teardown
    super
    FileUtils.rm_rf @_folder if @_folder
  end

  private

  # The top is blue and the rest is green, so that a test sees which side is up.
  def draw(width, height, ending: ".jpg", orientation: nil, position: false, profile: nil, **options)
    drawn = Vips::Image.black(width, height, bands: 3).draw_rect([60, 150, 60], 0, 0, width, height, fill: true)
      .draw_rect([40, 90, 230], 0, 0, width, height / 4, fill: true).copy(interpretation: :srgb)
    drawn = drawn.rot(:d270) if orientation == 6
    drawn = drawn.icc_transform(profile, input_profile: "srgb") if profile
    drawn = drawn.mutate do |picture|
      picture.set_type! GObject::GINT_TYPE, "orientation", orientation if orientation
      picture.set_type! GObject::GSTR_TYPE, "exif-ifd3-GPSLatitude", "1/1 2/1 3/1" if position
      picture.set_type! GObject::GSTR_TYPE, "exif-ifd0-Model", "Prova" if position
    end
    in_file("picture#{ending}") { drawn.write_to_file(it, **options) }
  end

  # For a test that looks at every photo there is.
  def without_other_photos
    Post.update_all poster_id: nil
    [Photo::WebVersion, Photo].each(&:delete_all)
  end

  def in_file(name)
    @_folder ||= Dir.mktmpdir
    File.join(@_folder, "#{SecureRandom.hex 4}-#{name}").tap { yield it }
  end

  def upload(path, name: File.basename(path)) = ActionDispatch::Http::UploadedFile.new(tempfile: File.open(path), filename: name)

  def new_photo(path = draw(60, 40), album: albums(:castanyada), **) = album.photos.create!(picture: upload(path), **)

  # Those of the fixtures have only their rows.
  def with_original(photo) = photo.tap { it.update! picture: upload(draw(60, 40)) }

  # With its sizes made and copied.
  def ready_photo(...)
    photo = nil
    perform_enqueued_jobs { photo = new_photo(...) }
    photo.reload
  end

  # The purge of the pages asks for itself again until its turn comes, which here is without end.
  def perform_enqueued_jobs(only: nil, except: (EdgePurgeJob unless only), **) = super

  def public_disk = ActiveStorage::Blob.services.fetch(StoredFile::PUBLIC)
  def on_disk(key) = File.exist?(public_disk.path_for(key))
  def keys_of(photo) = photo.web_versions.reload.map { it.key }
  def picture_of(version) = Vips::Image.new_from_buffer(version.file.download, "")
  def with_ending(ending, content) = in_file("file#{ending}") { File.binwrite it, content }
end
