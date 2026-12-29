class Block::Columns < Block
  FIELDS = %i[count]
  COUNTS = %w[2 3 4]

  one_of :count, COUNTS

  def self.holds = LEAVES
  def self.places = COUNTS.last.to_i

  # What is in a column that is not shown any more stays, for whoever wants it back.
  def shown_columns = count.to_i.times.map { shown_inside it }
  def held_and_shown = shown_columns.flatten
  def only_pictures? = held_and_shown.all? { it.kind == "picture" }
  def only_small_pictures? = only_pictures? && held_and_shown.all? { it.size == "small" }

  # Then those of one row end at the same height, also where a caption needs two lines.
  def one_tile_each? = only_pictures? && held_and_shown.all?(&:tile?) && shown_columns.none?(&:many?)

  # As the view does it: two columns in a row, and the third in a row of its own that its pictures share.
  def pictures_across_phone(column)
    return 1 unless only_pictures?

    (count == "3" && column == 2) ? shown_inside(column).size : 2
  end

  def leaves_out?(block) = super || block.column >= count.to_i
  def nothing_to_show? = shown_columns.all?(&:empty?)
  def waits_for_part? = nothing_to_show? && count.to_i.times.any? { |column| inside(column).any? { !it.hidden && it.waits_for_part? } }
end
