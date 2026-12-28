# What the page of the classes takes from the workspace: the packs that are on sale, with their prices, or the form to
# ask for classes.
class Block::Classes < Block
  FIELDS = %i[shows]
  SHOWS = %w[packs request]

  one_of :shows, SHOWS

  def waits_for_part? = !Part.on?(:classes)
  def nothing_to_show? = waits_for_part?

  def packs = @_packs ||= PackOffer.listed.on_sale.in_order.load
end
