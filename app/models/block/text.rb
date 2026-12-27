class Block::Text < Block
  FIELDS = %i[body]
  BLOCK_TAGS = %r{</?(?:blockquote|br|div|h\d|li|p|t[dhr])\b}

  def html = SafeText.clean(body.body&.to_html)
  # On one line. Two paragraphs do not become one word.
  def words = Nokogiri::HTML5.fragment(html.gsub(BLOCK_TAGS) { " #{it}" }).text.squish
  def copy_to(edition, **) = super.tap { it.body = body.body&.to_html }
  def nothing_to_show? = body.blank? && !body.body&.to_html.to_s.match?(/<(hr|table)\b/)
end
