# The rich text that visitors get. Only what is listed here stays, whatever is stored: a text can also
# come from an import or from a paste.
class SafeText < Rails::HTML::PermitScrubber
  TAGS = %w[a b blockquote br div em figure h2 h3 h4 hr i li mark ol p s strong table tbody td th thead tr u ul]
  ATTRIBUTES = %w[colspan href rowspan start]
  # A page has one h1, its title.
  OTHER_HEADINGS = {"h1" => "h2", "h5" => "h4", "h6" => "h4"}
  # Words in the red of the Casal. The editor keeps them only with their colour written, and the page has it in
  # its own styles.
  HIGHLIGHT = "color: var(--color-red);"
  # The words inside are not text.
  CODE = %w[script style template noscript iframe object]

  # Where a link may lead: the web, mail, telephone and our own addresses. Browsers skip spaces and
  # control characters in an address, so they are taken out before looking, and read /\ as the start of
  # another site.
  def self.link?(address) = address.to_s.gsub(/[[:cntrl:][:space:]]/, "").match?(%r{\A(https?://|mailto:|tel:|/(?!\\)|#)}i)

  # A link to our own site stays in the language of the page.
  def self.clean(html, locale: I18n.locale) = Rails::HTML5::SafeListSanitizer.new.sanitize(html, scrubber: new(locale)).to_s.html_safe

  # What somebody typed as plain text. Nothing in it is HTML.
  def self.from_plain(text) = text.split(/\n{2,}/).map { "<p>#{ERB::Util.html_escape(it).gsub("\n", "<br>")}</p>" }.join

  def initialize(locale)
    super()
    @locale = locale
    self.tags = TAGS
    self.attributes = ATTRIBUTES
  end

  def scrub(node)
    node.name = OTHER_HEADINGS.fetch(node.name, node.name) if node.element?
    super.tap { node["style"] = HIGHLIGHT if node.name == "mark" }
  end

  private

  def scrub_node(node)
    CODE.include?(node.name) ? node.remove : super
  end

  def scrub_attribute(node, attribute)
    attribute.value = attribute.value.strip
    super
    return unless attribute.name == "href"
    return node.remove_attribute("href") unless self.class.link?(attribute.value)

    node["href"] = Address.link_in(@locale, attribute.value)
  end
end
