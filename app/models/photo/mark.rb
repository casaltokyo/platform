# The logo of the Casal and the name of the photographer, or of the Casal when nobody wrote one, on a band in the
# lower corner of the photos of a gallery.
class Photo::Mark
  NAME = "Casal Català Tokyo"
  LOGO = Rails.root.join("config/gallery_logo.png").to_s
  FONT = Rails.root.join("config/fonts/BIZUDPGothic-Regular.ttf").to_s

  # Readable in the smallest size, and no more than a line in the largest.
  HEIGHTS = 22..64
  PART_OF_WIDTH = 0.032
  # Of a picture that is very wide or very narrow it covers no more than this.
  MOST_OF_HEIGHT = 0.2

  def initialize(photographer)
    @photographer = photographer
  end

  def words = @photographer.present? ? I18n.t("gestio.photos.credit", name: @photographer, locale: :ca) : NAME

  def put_on(picture)
    in_colours = coloured(picture)
    band = fitting(band((picture.width * PART_OF_WIDTH).round.clamp(HEIGHTS)), picture)
    marked = in_colours.composite2(band, :over, x: picture.width - band.width, y: picture.height - band.height).cast(:uchar)
    in_colours.has_alpha? ? marked : marked.extract_band(0, n: 3)
  end

  private

  # A profile for greys would not fit the three colours.
  def coloured(picture)
    return picture if picture.interpretation == :srgb

    picture.colourspace(:srgb).mutate { |copy| copy.remove! "icc-profile-data" if picture.get_fields.include? "icc-profile-data" }
  end

  def band(height)
    text = Vips::Image.text(CGI.escape_html(words), font: "BIZ UDPGothic #{(height * 0.6).round}", fontfile: FONT, dpi: 72)
    logo = Vips::Image.thumbnail(LOGO, height, height:, size: :force)
    space = height / 3
    width = height + space + text.width + space

    ink = text.embed(height + space, (height - text.height) / 2, width, height)
    alpha = (ink > 160).ifthenelse(ink, 160)
    white = ink.new_from_image([255, 255, 255])
    letters = (white * ink / 255).cast(:uchar).bandjoin(alpha.cast(:uchar)).copy(interpretation: :srgb)
    letters.insert(logo.extract_band(0, n: 3).bandjoin(255).copy(interpretation: :srgb), 0, 0)
  end

  def fitting(band, picture)
    scale = [1, picture.width.fdiv(band.width), picture.height * MOST_OF_HEIGHT / band.height].min
    (scale < 1) ? band.thumbnail_image([(band.width * scale).floor, 1].max, height: [(band.height * scale).ceil, 1].max, size: :force) : band
  end
end
