# What a notice says to the families, in the language that is spoken. The mail and the text to paste come from here.
module FamilyMessagesHelper
  def family_subject(notice) = t(notice.kind, scope: "family_mailer.subjects", name: family_heading(notice))

  def family_heading(notice) = notice.calendar? ? notice.term.name : name_of_activity(notice.activity)

  def family_rows(notice)
    return changed_rows(notice) if notice.change?
    return {} unless notice.details?

    session = notice.activity
    {
      when: [activity_times(session)],
      where: session.venue ? [session.venue.name, session.venue.address] : [t("public.programmes.session.no_place")],
      meeting_point: [*session.venue&.meeting_point],
      price: session_prices(session),
      sign_up: [sign_up_status(session)]
    }.compact_blank.transform_keys { t it, scope: "family_mailer.rows" }
  end

  def family_letter(notice)
    return unless notice.details?

    edition = notice.activity.live_edition(I18n.locale) or return
    edition.load_texts
    edition.blocks_in.select(&:shown?).grep(Block::Text).filter_map { on_lines(it.html).strip.presence }.join("\n\n").presence
  end

  # The day, the hours and the place of each session of the calendar, with its name. The price is said once when it is the
  # same for all.
  def family_calendar(notice)
    return [] unless notice.calendar?

    shared = one_price(notice)
    notice.sessions.map { [name_of_activity(it), activity_in_one_line(it), *(session_prices(it) unless shared)] }
  end

  def one_price(notice)
    prices = notice.sessions.map { session_prices it }.uniq
    prices.sole if prices.one?
  end

  # A template leaves empty lines where it says nothing. What comes out is not HTML.
  def without_gaps(text) = String.new(text).gsub(/\n{3,}/, "\n\n").strip

  # A public address with its label. It is the same for everybody, so whoever gets it from somebody else sees no child.
  def family_link(notice)
    locale = locale_of(I18n.locale)
    session = notice.activity
    case notice.kind
    when "calendar" then [t("family_mailer.links.programme"), programme_url(locale:)]
    when "details"
      form = takes_children?(session) && sign_up_here?(session)
      form ? [t("family_mailer.links.sign_up"), places_url(slug: slug_of(session), locale:)] : [t("family_mailer.links.session"), session.page_url(I18n.locale)]
    when "change" then [t("family_mailer.links.session"), session.page_url(I18n.locale)] if Activity.on_site? && session.visible?
    end
  end
end
