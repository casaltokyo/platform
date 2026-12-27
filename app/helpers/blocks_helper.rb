module BlocksHelper
  def block_link(link) = Address.link_in(I18n.locale, link)

  # Three figures, because the Catalan of Rails would round 117 to 100.
  def file_size(file) = number_to_human_size(file.byte_size, precision: 3, significant: true)

  def block_fields(block, &) = fields("blocks[#{block.id}]", model: block, &)

  # The one that is chosen stays in the list, also when it cannot be in the mail any more.
  def activities_for_card(chosen)
    @_activities_to_choose ||= Block::ActivityCard.to_choose.includes(:current_editions).to_a
    [*@_activities_to_choose, chosen].compact.uniq.map { ["#{l it.starts_at.to_date, format: :short} · #{record_name it}", it.id] }
  end
end
