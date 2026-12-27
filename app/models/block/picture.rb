class Block::Picture < Block
  FIELDS = %i[photo_id caption link]

  setting :photo_id, :caption
  link_setting

  def photo_ids = [photo_id].compact
  def nothing_to_show? = photos.none?(&:ready?)
end
