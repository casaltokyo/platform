# A section of a page: a heading and other blocks, on a colour or a picture from side to side.
class Block::Band < Block
  FIELDS = %i[title colour bar photo_id photo_strength]
  COLOURS = %w[white grey yellow burgundy navy dark black]
  BARS = %w[yellow red none]
  STRENGTHS = %w[faint clear]

  self.worded = %i[title]

  setting :title, :photo_id
  one_of :colour, COLOURS
  one_of :bar, BARS
  one_of :photo_strength, STRENGTHS

  def self.holds = OF_PAGES - %w[band]
  def self.places = 1

  def photo_ids = [photo_id].compact
  def held_and_shown = shown_inside.flat_map { [it, *it.held_and_shown] }
  def centred? = bar == "none"

  def beside_title = title ? shown_inside.take_while { it.kind == "button" } : []
  def below_title = shown_inside.drop(beside_title.size)

  # A section made for a list of a part that is off would be a heading with a link to nowhere.
  def nothing_to_show? = (title.nil? && shown_inside.empty?) || inside.any? { !it.hidden && it.waits_for_part? }
end
