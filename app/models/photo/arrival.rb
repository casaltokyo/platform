# A file that somebody uploads as a photo: whether it is accepted, by what is in it and not by its name.
class Photo::Arrival
  CONTENT_TYPES = %w[image/heic image/heif image/jpeg image/png image/webp]
  LOADERS = %w[heifload jpegload pngload webpload]
  MOST_BYTES = 40.megabytes
  # An iPhone takes 48 million. A small file can unfold into many more, and fill the memory.
  MOST_PIXELS = 50_000_000
  PREVIEW_WIDTH = 800
  CAMERA_ENDINGS = %w[.arw .cr2 .cr3 .dng .nef .nrw .orf .raf .rw2]

  attr_reader :content_type, :width, :height

  def initialize(path, filename)
    @path, @filename = path, filename
    @reason = check
  end

  # A sentence for whoever uploads it, or nil when the file is accepted.
  def refusal
    I18n.t(@reason, scope: "photos.refusals", name: @filename, megabytes: MOST_BYTES / 1.megabyte, megapixels: MOST_PIXELS / 1_000_000) if @reason
  end

  # Large enough to see who is in it. A file that is cut short raises, or part of the picture would be missing
  # without a word.
  def preview
    content = Photo::Memory.free_after do
      picture = Vips::Image.thumbnail(@path, PREVIEW_WIDTH, height: PREVIEW_WIDTH * 2, size: :down, fail_on: :truncated)
      picture = picture.flatten(background: 255) if picture.has_alpha?
      picture.jpegsave_buffer(Q: 75, keep: :icc)
    end
    {io: StringIO.new(content), filename: "preview.jpg", content_type: "image/jpeg", identify: false, metadata: {analyzed: true}}
  end

  private

  def check
    return :too_heavy if File.size(@path) > MOST_BYTES

    @content_type = File.open(@path, "rb") { Marcel::MimeType.for it }
    return (camera_file? ? :camera_file : :other_type) unless @content_type.in? CONTENT_TYPES

    measure
    :too_many_pixels if width * height > MOST_PIXELS
  rescue Vips::Error
    :broken
  end

  # Reads only the head of the file.
  def measure
    head = Vips::Image.new_from_file(@path, access: :sequential)
    raise Vips::Error, "Unexpected loader" unless head.get("vips-loader").in? LOADERS

    @width, @height = head.autorot.size
  end

  def camera_file? = File.extname(@filename).downcase.in?(CAMERA_ENDINGS) || (@content_type == "image/tiff" && File.binread(@path, 64.kilobytes).include?("NIKON"))
end
