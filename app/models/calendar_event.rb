# An event of ours in a calendar of Google: an activity, or a public holiday of Japan. Two are equal when
# there is nothing to write. starts and ends are times, or days for a whole day, and then the last one is not
# included.
class CalendarEvent < Data.define(:id, :title, :description, :location, :starts, :ends, :status, :recurrence, :visibility)
  # Google takes digits and the letters from a to v. Its own identifiers never look like these, which are
  # the one of the activity without hyphens, and a holiday with its date.
  OURS = /\A(\h{12}7\h{19}|festiu\d{8})\z/

  # Google keeps what ends on this day or later. It stays the same, or the older events would be removed.
  KEPT_FROM = Date.new(2026, 1, 1)

  class << self
    def ours?(id) = OURS.match?(id)

    def wanted_in(calendar)
      case calendar
      in "public" then for_everybody
      in "board" then for_board
      end
    end

    def from_google(event)
      starts, ends = event.values_at("start", "end").map { it["date"] ? Date.iso8601(it["date"]) : Time.iso8601(it["dateTime"]).utc }
      new(id: event["id"], title: event["summary"], description: event["description"], location: event["location"], starts:, ends:, status: event["status"], recurrence: event["recurrence"], visibility: event["visibility"])
    end

    private

    # One calendar for both languages.
    def for_everybody
      return [] unless Activity.on_site?

      kept(:public).shown_in(Edition::LANGUAGES).not_cancelled.for_calendar.map do |activity|
        texts = Edition::LANGUAGES.filter_map { activity.live_edition(it) }
        links = texts.map { I18n.t("public.calendar_feeds.more", address: activity_page(activity, it.language), locale: it.language) }
        of activity, title: texts.map(&:name).uniq.join(" / "), description: links.join("\n")
      end
    end

    def for_board
      activities = kept(:board).not_cancelled.includes(:current_editions, :venue).map do |activity|
        name = activity.name || I18n.t("gestio.records.untitled", locale: :ca)
        tentative = activity.has_page? && activity.tentative?
        of activity, title: tentative ? I18n.t("gestio.calendars.tentative", name:, locale: :ca) : name,
          description: routes.gestio_activity_text_url(activity, language: activity.language_written, **host), status: tentative ? "tentative" : "confirmed"
      end
      activities + holidays
    end

    def kept(who) = Activity.in_calendar(who).where(ends_at: KEPT_FROM.beginning_of_day..)

    def holidays
      Holiday.from(KEPT_FROM).map do |holiday|
        new(id: "festiu#{holiday.date.strftime "%Y%m%d"}", title: I18n.t("gestio.calendars.holiday", name: holiday.name, locale: :ca), starts: holiday.date, ends: holiday.date.next_day)
      end
    end

    def of(activity, **)
      venue = activity.venue
      new(id: activity.id.delete("-"), location: venue && venue.name_and_address([venue.name_ca, venue.name_ja].uniq.join(" / ")), starts: activity.starts_at.utc, ends: activity.ends_at.utc, **)
    end

    def activity_page(activity, language) = URI.join(routes.root_url(**host), Address.in_language(language.to_sym, activity.path)).to_s

    def routes = Rails.application.routes.url_helpers

    # That of the links in mails.
    def host = ActionMailer::Base.default_url_options
  end

  def initialize(description: nil, location: nil, status: "confirmed", recurrence: nil, visibility: nil, **) = super

  # The time zone is only the one that Google shows it in: the times say theirs.
  def to_google
    {id:, summary: title, description:, location:, status:, visibility:, start: moment(starts), end: moment(ends)}.compact
  end

  private

  def moment(time) = time.is_a?(Date) ? {date: time.iso8601} : {dateTime: time.iso8601, timeZone: "Asia/Tokyo"}
end
