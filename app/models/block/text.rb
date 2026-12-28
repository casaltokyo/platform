class Block::Text < Block
  FIELDS = %i[body]
  BLOCK_TAGS = %r{</?(?:blockquote|br|div|h\d|li|p|t[dhr])\b}

  self.worded = %i[body]

  # Clean, and with its links as they are: SafeText leaves them alone in the main language.
  def self.as_written(html) = SafeText.clean(html, locale: I18n.default_locale).to_str

  # Two paragraphs do not become one word when their tags go.
  def self.spaced(html) = Nokogiri::HTML5.fragment(html.gsub(BLOCK_TAGS) { " #{it}" })

  def html = SafeText.clean(body.body&.to_html)
  def links = Nokogiri::HTML5.fragment(html).css("a[href]").pluck("href")
  def checked? = true
  # On one line.
  def words = spaced.text.squish
  def first_paragraph = spaced.css("p").lazy.map { it.text.squish }.find(&:present?)
  def copy_to(edition, **) = super.tap { it.body = body.body&.to_html }
  def texts = words.empty? ? {} : {body: self.class.as_written(body.body.to_html)}
  def with_words(words) = {**super, body: body.body&.to_html, **words.transform_values { self.class.as_written it }}
  def nothing_to_show? = body.blank? && !body.body&.to_html.to_s.match?(/<(hr|table)\b/)

  private

  def spaced = self.class.spaced(html)
end
