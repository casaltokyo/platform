class Block::Button < Block
  FIELDS = %i[label link colour]
  COLOURS = %w[black yellow]

  setting :label
  link_setting
  validates :label, :link, presence: true, on: :publication, unless: :hidden
  one_of :colour, COLOURS

  def nothing_to_show? = label.nil? || !SafeText.link?(link)
end
