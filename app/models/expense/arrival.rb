# A file that somebody uploads as a receipt: whether it is accepted, and how a browser can show it. An
# iPhone takes pictures that most browsers cannot open.
class Expense::Arrival
  # What fits on a screen next to the form, with letters that can be read.
  LONGEST_SIDE = 1800

  # A sentence for whoever uploads it, or nil when the file is accepted.
  attr_reader :refusal

  # What each of the two attachments takes. picture is nil for a PDF.
  attr_reader :file, :picture

  def initialize(upload)
    @path, @name = upload.path, upload.original_filename
    @type = File.open(@path, "rb") { Marcel::MimeType.for it }
    @refusal = pdf? ? refusal_of_pdf : Photo::Arrival.new(@path, @name).refusal
    @picture = picture_for_browsers unless @refusal || pdf?
    @file = attachable(upload.tempfile, @name, @type) unless @refusal
  end

  private

  def pdf? = @type == "application/pdf"

  def refusal_of_pdf
    most = Photo::Arrival::MOST_BYTES
    I18n.t("expenses.refusals.heavy_pdf", megabytes: most / 1.megabyte) if File.size(@path) > most
  end

  # A file that is cut short passes the first look, which reads only its beginning.
  def picture_for_browsers
    attachable(StringIO.new(jpeg_of(@path)), "rebut.jpg", "image/jpeg")
  rescue Vips::Error
    @refusal = I18n.t("photos.refusals.broken", name: @name)
    nil
  end

  def attachable(io, filename, content_type) = {io:, filename:, content_type:, identify: false, metadata: {analyzed: true}}

  def jpeg_of(path)
    Photo::Memory.free_after do
      picture = Vips::Image.thumbnail(path, LONGEST_SIDE, height: LONGEST_SIDE, size: :down, fail_on: :truncated)
      picture = picture.flatten(background: 255) if picture.has_alpha?
      picture.jpegsave_buffer(Q: 82, keep: :icc)
    end
  end
end
