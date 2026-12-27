class Block::Columns < Block
  FIELDS = %i[count]
  COUNTS = %w[2 3 4]

  one_of :count, COUNTS

  def self.holds = LEAVES

  # What is in a column that is not shown any more stays, for whoever wants it back.
  def shown_columns = count.to_i.times.map { shown_inside it }
  def held_and_shown = shown_columns.flatten
  def nothing_to_show? = shown_columns.all?(&:empty?)
end
