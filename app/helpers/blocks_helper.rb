module BlocksHelper
  # A link that a member wrote. One to our own site stays in the language of the page.
  def block_link(link) = link.match?(%r{\A/(?!/)}) ? address_in(I18n.locale, link) : link

  # Three figures, because the Catalan of Rails would round 117 to 100.
  def file_size(file) = number_to_human_size(file.byte_size, precision: 3, significant: true)

  # The fields of a block in the editor, with the names that SavesTexts reads.
  def block_fields(block, &) = fields("blocks[#{block.id}]", model: block, &)

  # Whether publishing can find something missing in it.
  def block_checked?(block) = block.respond_to?(:link)
end
