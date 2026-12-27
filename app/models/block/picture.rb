class Block::Picture < Block
  FIELDS = %i[photo_id caption link size]
  SIZES = %w[wide medium small]

  self.worded = %i[caption]

  setting :photo_id, :caption
  link_setting
  one_of :size, SIZES

  def photo_ids = [photo_id].compact
  def nothing_to_show? = ready_photos.empty?
end
