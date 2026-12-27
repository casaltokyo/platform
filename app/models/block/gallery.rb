class Block::Gallery < Block
  FIELDS = [{photo_ids: []}]

  setting(:photo_ids) { it.compact_blank }

  def photo_ids = super || []
  def nothing_to_show? = photos.none?(&:ready?)
end
