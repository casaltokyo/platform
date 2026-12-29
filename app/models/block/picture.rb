class Block::Picture < Block
  FIELDS = %i[photo_id caption link size]
  # How wide the page shows each size, in pixels, as its view does.
  WIDTHS = {"wide" => 740, "medium" => 370, "small" => 185}
  SIZES = WIDTHS.keys
  PAGE_WIDTH = 980

  self.worded = %i[caption]

  setting :photo_id, :caption
  link_setting
  one_of :size, SIZES

  def columns = (parent if parent.is_a?(Block::Columns))
  def across = columns ? columns.count.to_i : 1
  def across_phone = columns ? columns.pictures_across_phone(column) : 1

  def tile? = says_where?("wide")
  def sign? = says_where?("small")
  def leads_somewhere? = SafeText.link?(link)

  def photo_ids = [photo_id].compact
  def nothing_to_show? = ready_photos.empty?

  private

  def says_where?(as_large) = !!caption && leads_somewhere? && size == as_large
end
