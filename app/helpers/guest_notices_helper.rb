module GuestNoticesHelper
  # What the platform says by itself. The words of a member come after it.
  def notice_sentences(notice, money:)
    case notice.kind
    when "reminder" then [t("guest_mailer.sentences.reminder")]
    when "change" then [money ? t("open.bookings.changes.moved") : t("guest_mailer.sentences.change")]
    when "cancellation" then [t("guest_mailer.sentences.cancellation"), *(t("guest_mailer.sentences.money_back") if money)]
    else []
    end
  end

  # What it is now, or was when the notice was sent, and before when that is something else. Each row is a label with its
  # lines.
  def changed_rows(notice)
    before, now = notice.before, notice.sent? ? GuestNotice::Facts.from(notice.facts_sent) : GuestNotice::Facts.of(notice.activity)
    place = ->(facts) { [facts.name, facts.address].compact.join(", ").presence }
    was = ->(words) { t("guest_mailer.before", words:) if words }

    {
      when: [activity_times(now), *(was[activity_times(before)] unless now.same_time?(before))],
      where: [place[now], *(was[place[before]] unless now.same_place?(before))].compact,
      meeting_point: [now.meeting_point, *(was[before.meeting_point] unless now.same_meeting_point?(before))].compact
    }.compact_blank.transform_keys { t it, scope: "guest_mailer.rows" }
  end

  def notices_of(about) = about.is_a?(Term) ? gestio_term_path(about) : gestio_activity_guest_notices_path(about)

  # The mail for the families without the way to stop it, as a text that a page can show in a field.
  def text_to_paste(notice, language)
    I18n.with_locale(language) { without_gaps(render(partial: "family_mailer/words", formats: [:text], locals: {notice:})) }
  end

  def notice_name(notice) = t(notice.kind, scope: "gestio.guest_notices.kinds")

  def notice_state(notice)
    return t("gestio.guest_notices.states.sent", time: l(notice.sent_at, format: :short), name: notice.sent_by.name) if notice.sent?

    t(notice.dismissed? ? "dismissed" : "waiting", scope: "gestio.guest_notices.states")
  end
end
