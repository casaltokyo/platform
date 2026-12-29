# A photo as one network shows it: whole, and never cut, because a poster has its text up to the edges. What the
# network would cut is filled with white instead.
class SocialDraft::Picture
  QUALITIES = [90, 80, 65, 45]

  def initialize(photo, network)
    @photo = photo
    @network = network
  end

  def to_jpeg
    Photo::Memory.free_after do
      picture = framed
      contents = QUALITIES.lazy.map { picture.jpegsave_buffer(Q: it, keep: :icc) }
      contents.find { it.bytesize <= @network.most_bytes } || raise(ArgumentError, "Too heavy for #{@network.name}")
    end
  end

  private

  def framed
    width, height = @network.box
    picture = Vips::Image.thumbnail_buffer(@photo.page_versions.last.file.download, width, height:, size: :down, export_profile: "srgb")
    picture = picture.flatten(background: 255) if picture.has_alpha?

    least, most = @network.ratios.minmax
    frame = [[picture.width, (picture.height * least).ceil].max, [picture.height, (picture.width / most).ceil].max]
    picture.gravity(:centre, *frame, extend: :white).copy_memory
  end
end
