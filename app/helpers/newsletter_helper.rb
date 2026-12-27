# An issue of the newsletter as a mail. Gmail drops the style sheet of a mail in some accounts and Outlook
# understands little of it, so each tag carries its own style. The sheet in the layout only adds the dark colours.
module NewsletterHelper
  FONT = "font-family:Helvetica,Arial,'Hiragino Sans','Yu Gothic',Meiryo,sans-serif"
  TAG_STYLES = {
    "a" => "color:#002e5d;text-decoration:underline",
    "blockquote" => "margin:0 0 16px;padding:0 0 0 16px;border-left:4px solid #f8b62d",
    "h2" => "margin:28px 0 16px;font-size:22px;line-height:1.3;font-weight:bold",
    "h3" => "margin:0 0 12px;font-size:18px;line-height:1.3;font-weight:bold",
    "h4" => "margin:0 0 12px;font-size:16px;line-height:1.3;font-weight:bold",
    "hr" => "margin:24px 0;border:0;border-top:1px solid #cccccc",
    "li" => "margin:0 0 6px",
    "ol" => "margin:0 0 16px;padding:0 0 0 24px",
    "p" => "margin:0 0 16px",
    "table" => "border-collapse:collapse;margin:0 0 16px",
    "td" => "border:1px solid #cccccc;padding:6px 10px;text-align:left;vertical-align:top",
    "th" => "border:1px solid #cccccc;padding:6px 10px;text-align:left;vertical-align:top",
    "ul" => "margin:0 0 16px;padding:0 0 0 24px"
  }

  # An address of the site needs its host in a mail, and leads to the page in the language of the text.
  def mail_address_of(link)
    link = Address.link_in(I18n.locale, link)
    Address.of_site?(link) ? "#{root_url(locale: nil).chomp "/"}#{link}" : link
  end

  def mail_html(html)
    fragment = mail_fragment(html)
    fragment.css(TAG_STYLES.keys.join(",")).each { it["style"] = TAG_STYLES.fetch(it.name) }
    fragment.css("a").each { it["class"] = "link" }
    fragment.css("td p:last-child, th p:last-child").each { it["style"] = "margin:0" }
    fragment.to_html.html_safe
  end

  # For the version without format, one paragraph on each line.
  def mail_plain(html)
    fragment = mail_fragment(html)
    fragment.css("a[href]").each { it.content = "#{it.text} (#{it["href"].delete_prefix "mailto:"})" unless it.text.squish == it["href"].delete_prefix("mailto:") }
    fragment.css("li").each { it.prepend_child "- " }
    fragment.css("br").each { it.replace "\n" }
    fragment.css("th, td").each { it.add_child " " }
    fragment.css("blockquote, h2, h3, h4, li, p, tr").each { it.add_child "\n" }
    fragment.text.lines.map(&:squish).reject(&:empty?).join("\n")
  end

  # The day, the hours and the place, in the order that readers know. One that is only announced has no hours yet.
  def activity_in_one_line(activity)
    from, to = activity.starts_at, activity.ends_at
    several_days = from.to_date != to.to_date
    day = l(from.to_date, format: :weekday)
    day = t("public.activities.from_to", from: day, to: l(to.to_date, format: :weekday)) if several_days
    hours = several_days ? l(from, format: :hour) : t("public.activities.from_to", from: l(from, format: :hour), to: l(to, format: :hour))

    [day, (hours unless activity.save_the_date?), activity.venue&.name].compact.join(" | ")
  end

  # What a list of mails shows after the subject.
  def mail_opening(editions)
    editions.map { |edition| edition.shown_blocks.grep(Block::ActivityCard).map { it.activity.live_edition(edition.language).name }.join(" · ").presence || edition.first_sentences(1) }.compact.join(" / ")
  end

  def subject_in_words(subject) = Subscription.name_of(subject, locale: :ca)

  # The one that is chosen stays in the list, also when it cannot be in the mail any more.
  def activities_for_card(chosen)
    @_activities_to_choose ||= Block::ActivityCard.to_choose.includes(:current_editions, :live_editions).to_a
    [*@_activities_to_choose, chosen].compact.uniq.map { ["#{l it.starts_at.to_date, format: :short} · #{record_name it}", it.id] }
  end

  private

  def mail_fragment(html)
    Nokogiri::HTML5.fragment(html).tap { |fragment| fragment.css("a[href]").each { it["href"] = mail_address_of(it["href"]) } }
  end
end
