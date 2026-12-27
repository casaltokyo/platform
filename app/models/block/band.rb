# A section of a page: a heading and other blocks, on a colour or a picture from side to side.
class Block::Band < Block
  FIELDS = %i[title colour photo_id]
  COLOURS = %w[white grey yellow burgundy navy dark]

  setting :title, :photo_id
  one_of :colour, COLOURS

  def self.holds = KINDS - %w[band]

  def photo_ids = [photo_id].compact
  def nothing_to_show? = title.nil? && shown_inside.empty?
end
