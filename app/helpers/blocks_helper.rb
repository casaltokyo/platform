module BlocksHelper
  def block_link(link) = Address.link_in(I18n.locale, link)

  # Three figures, because the Catalan of Rails would round 117 to 100.
  def file_size(file) = number_to_human_size(file.byte_size, precision: 3, significant: true)

  def block_fields(block, &) = fields("blocks[#{block.id}]", model: block, &)

  # Whether publishing can find something missing in it.
  def block_checked?(block) = block.respond_to?(:link)
end
