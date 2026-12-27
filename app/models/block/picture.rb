class Block::Picture < Block
  FIELDS = %i[photo_id caption link size]
  # How wide the page shows each size, in pixels, as its view does.
  WIDTHS = {"wide" => 740, "medium" => 370, "small" => 185}
  SIZES = WIDTHS.keys

  self.worded = %i[caption]

  setting :photo_id, :caption
  link_setting
  one_of :size, SIZES

  def photo_ids = [photo_id].compact
  def nothing_to_show? = ready_photos.empty?
end
