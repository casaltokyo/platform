class Block::Gallery < Block
  FIELDS = [:layout, {photo_ids: []}]
  LAYOUTS = %w[squares whole]

  setting(:photo_ids) { it.compact_blank }
  one_of :layout, LAYOUTS

  def photo_ids = super || []
  def nothing_to_show? = ready_photos.empty?
end
