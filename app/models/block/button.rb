class Block::Button < Block
  FIELDS = %i[label link colour place]
  COLOURS = %w[black yellow red]
  PLACES = %w[left center]

  self.worded = %i[label]

  setting :label
  link_setting
  validates :label, :link, presence: true, on: :publication, unless: :left_out?
  one_of :colour, COLOURS
  one_of :place, PLACES

  def nothing_to_show? = label.nil? || !SafeText.link?(link)
end
