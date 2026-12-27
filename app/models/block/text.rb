class Block::Text < Block
  FIELDS = %i[body]
  BLOCK_TAGS = %r{</?(?:blockquote|br|div|h\d|li|p|t[dhr])\b}

  # With the links as they were written, for another text and not for a page.
  AS_WRITTEN = I18n.default_locale

  self.worded = %i[body]

  def html = SafeText.clean(body.body&.to_html)
  # On one line. Two paragraphs do not become one word.
  def words = Nokogiri::HTML5.fragment(html.gsub(BLOCK_TAGS) { " #{it}" }).text.squish
  def copy_to(edition, **) = super.tap { it.body = body.body&.to_html }
  def texts = words.empty? ? {} : {body: SafeText.clean(body.body.to_html, locale: AS_WRITTEN).to_str}
  def with_words(words) = {**super, body: body.body&.to_html, **words.transform_values { SafeText.clean(it, locale: AS_WRITTEN).to_str }}
  def nothing_to_show? = body.blank? && !body.body&.to_html.to_s.match?(/<(hr|table)\b/)
end
