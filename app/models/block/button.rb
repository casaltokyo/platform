class Block::Button < Block
  FIELDS = %i[label link colour]
  COLOURS = %w[black yellow red]

  self.worded = %i[label]

  setting :label
  link_setting
  validates :label, :link, presence: true, on: :publication, unless: :left_out?
  one_of :colour, COLOURS

  def nothing_to_show? = label.nil? || !SafeText.link?(link)
end
