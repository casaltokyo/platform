# A picture or a PDF that goes to the AI, by what is in it and not by its name. A picture goes upright, as
# a JPEG of the size that the model sees, and without what the camera wrote in it, such as the position.
class Assistant::Document
  # The model makes a larger picture this small by itself.
  LONGEST_SIDE = 2576
  # What fits in the 20 MB of a request to Google, where a file takes a third more and the question comes on top.
  MOST_BYTES = 14.megabytes

  # blob is a file of Active Storage, or anything with byte_size and download.
  def initialize(blob)
    refuse :ai_heavy_file if blob.byte_size > Photo::Arrival::MOST_BYTES

    @content = blob.download
    @type = Marcel::MimeType.for(StringIO.new(@content))
    refuse :ai_other_file unless pdf? || @type.in?(Photo::Arrival::CONTENT_TYPES)
    refuse :ai_heavy_file if pdf? && @content.bytesize > MOST_BYTES
  end

  def pdf? = @type == "application/pdf"

  # The name of the file stays here, because people put names of people in it.
  def to_part
    return {type: "file", file: {filename: "document.pdf", file_data: data("application/pdf", @content)}} if pdf?

    {type: "image_url", image_url: {url: data("image/jpeg", Photo::Memory.free_after { jpeg })}}
  end

  private

  def jpeg
    head = Vips::Image.new_from_buffer(@content, "", access: :sequential)
    raise Vips::Error, "Unexpected loader" unless head.get("vips-loader").delete_suffix("_buffer").in? Photo::Arrival::LOADERS
    refuse :ai_heavy_file if head.width * head.height > Photo::Arrival::MOST_PIXELS

    picture = Vips::Image.thumbnail_buffer(@content, LONGEST_SIDE, height: LONGEST_SIDE, size: :down)
    picture = picture.flatten(background: 255) if picture.has_alpha?
    picture.jpegsave_buffer(Q: 90, keep: :none)
  rescue Vips::Error
    raise ApplicationGateway::Refused.because(:ai_broken_file), cause: nil
  end

  def data(type, content) = "data:#{type};base64,#{Base64.strict_encode64 content}"

  def refuse(reason) = raise(ApplicationGateway::Refused.because(reason))
end
