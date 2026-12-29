# A photo as one network shows it: whole, and never cut, because a poster has its text up to the edges. What the
# network would cut is filled with white instead.
class SocialDraft::Picture
  QUALITIES = [90, 80, 65, 45]

  # A page asks for each picture twice, to show it and to hand it to the phone, and one can take the server a second.
  # In the memory only: on the disk it would stay after its photo is deleted.
  RECENT = ActiveSupport::Cache::MemoryStore.new(size: 16.megabytes, expires_in: 5.minutes, compress: false)
  ONE_AT_A_TIME = Mutex.new

  def initialize(photo, network)
    @photo = photo
    @network = network
  end

  def to_jpeg = ONE_AT_A_TIME.synchronize { RECENT.fetch([source.key, @network.name]) { make } }

  private

  def source = @photo.page_versions.last.file

  def make
    Photo::Memory.free_after do
      picture = framed
      contents = QUALITIES.lazy.map { picture.jpegsave_buffer(Q: it, keep: :icc) }
      contents.find { it.bytesize <= @network.most_bytes } || raise(ArgumentError, "Too heavy for #{@network.name}")
    end
  end

  def framed
    width, height = @network.box
    picture = Vips::Image.thumbnail_buffer(source.download, width, height:, size: :down, export_profile: "srgb")
    picture = picture.flatten(background: 255) if picture.has_alpha?

    least, most = @network.ratios.minmax
    frame = [[picture.width, (picture.height * least).ceil].max, [picture.height, (picture.width / most).ceil].max]
    picture.gravity(:centre, *frame, extend: :white).copy_memory
  end
end
