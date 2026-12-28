# An issue of the newsletter as a mail. Gmail drops the style sheet of a mail in some accounts and Outlook
# understands little of it, so each tag carries its own style.
module NewsletterHelper
  FONT = "font-family:Helvetica,Arial,'Hiragino Sans','Yu Gothic',Meiryo,sans-serif"
  # What begins and ends a line.
  PIECES = "blockquote, div, figure, h2, h3, h4, li, ol, p, tr, ul"
  TAG_STYLES = {
    "a" => "color:#002e5d;text-decoration:underline",
    "blockquote" => "margin:0 0 16px;padding:0 0 0 16px;border-left:4px solid #f8b62d",
    "h2" => "margin:28px 0 16px;font-size:22px;line-height:1.3;font-weight:bold",
    "h3" => "margin:0 0 12px;font-size:18px;line-height:1.3;font-weight:bold",
    "h4" => "margin:0 0 12px;font-size:16px;line-height:1.3;font-weight:bold",
    "hr" => "margin:24px 0;border:0;border-top:1px solid #cccccc",
    "li" => "margin:0 0 6px",
    "mark" => "background-color:transparent;color:#e21c21",
    "ol" => "margin:0 0 16px;padding:0 0 0 24px",
    "p" => "margin:0 0 16px",
    "table" => "border-collapse:collapse;margin:0 0 16px",
    "td" => "border:1px solid #cccccc;padding:6px 10px;text-align:left;vertical-align:top",
    "th" => "border:1px solid #cccccc;padding:6px 10px;text-align:left;vertical-align:top",
    "ul" => "margin:0 0 16px;padding:0 0 0 24px"
  }

  # Whole: a mail has no address of its own from which to complete one.
  def mail_address_of(link)
    link = Address.link_in(I18n.locale, link)
    return "https:#{link}" if link.start_with?("//")

    Address.of_site?(link) ? "#{root_url(locale: nil).chomp "/"}#{link}" : link
  end

  # No issue leaves without it. A preview and a trial show that it is missing.
  def association_address(language) = RegisteredAddress.current&.in_language(language) || RegisteredAddress::MISSING

  def mail_link = {class: "link", style: TAG_STYLES["a"]}

  def mail_html(html)
    fragment = mail_fragment(html)
    fragment.css(TAG_STYLES.keys.join(",")).each { it["style"] = TAG_STYLES.fetch(it.name) }
    fragment.css("a").each { it["class"] = "link" }
    fragment.css("td p:last-child, th p:last-child").each { it["style"] = "margin:0" }
    fragment.to_html.html_safe
  end

  def mail_plain(html)
    fragment = mail_fragment(html)
    fragment.css(PIECES).each do |piece|
      piece.add_previous_sibling mail_gap(piece) if piece.at_xpath("preceding-sibling::node()[normalize-space()]")
      piece.add_child mail_gap(piece)
    end
    fragment.css("li").each { it.prepend_child "- " unless it.at_xpath("node()[normalize-space()][1][self::ul or self::ol]") }
    fragment.css("br").each { it.replace mail_gap(it) }
    fragment.css("a[href]").each do |link|
      address = link["href"].delete_prefix("mailto:")
      link.content = link.text.sub(/\s*\z/) { " (#{address})#{$&}" } unless link.text.squish == address
    end
    fragment.css("th, td").each { it.add_child " " }
    fragment.text.lines.map(&:squish).reject(&:empty?).join("\n")
  end

  def mail_preheader(editions)
    editions.map { |edition| edition.shown_blocks.grep(Block::ActivityCard).map { it.activity_text.name }.join(" · ").presence || edition.first_sentences(1) }.compact.join(" / ")
  end

  private

  # A row of a table stays in one line.
  def mail_gap(node) = node.ancestors("td, th").any? ? " " : "\n"

  def mail_fragment(html)
    Nokogiri::HTML5.fragment(html).tap { |fragment| fragment.css("a[href]").each { it["href"] = mail_address_of(it["href"]) } }
  end
end
