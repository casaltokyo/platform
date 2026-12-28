module AnnouncementsHelper
  # In the language of the page or of the mail.
  def announcement_in_one_line(announcement)
    [announcement.organization, t("public.announcements.until", day: l(announcement.ends_on, format: :long))].join(" · ")
  end

  # Announcement::Details::LINK lets nothing through but whole addresses of the web.
  def link_of_group(announcement) = link_to(announcement.link, announcement.link, rel: "nofollow noopener", class: "text-burgundy underline")

  def announcement_state(announcement)
    day = l(announcement.ends_on, format: :long) if announcement.ends_on
    if !announcement.approved? then t("gestio.announcements.states.waiting")
    elsif announcement.ended? then t("gestio.announcements.states.ended", day:)
    else t("gestio.announcements.states.current", day:)
    end
  end
end
