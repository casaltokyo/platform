module GuidesHelper
  # Each text of the screen as it is there today, and as a link when it is an entry of the menu.
  def guide_text(text)
    pieces = text.split(Guide::WORDS).each_with_index.map { |piece, index| index.odd? ? words_of_screen(piece) : piece }
    safe_join pieces
  end

  private

  def words_of_screen(key)
    words = t(key, scope: "gestio")
    entry = workspace_menu.flat_map(&:entries).find { "menu.#{it.name}" == key }
    entry ? link_to(words, public_send(entry.route), class: "font-bold underline") : tag.strong(words)
  end
end
