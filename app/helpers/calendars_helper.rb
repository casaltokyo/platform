module CalendarsHelper
  # The times are in UTC, so every application works out its own, also abroad.
  def calendar_feed(activities)
    calendar = Icalendar::Calendar.new
    calendar.prodid = "-//Casal Catala Tokyo//Calendari//CA"
    calendar.publish
    calendar.append_custom_property "X-WR-CALNAME", t("public.name")
    calendar.append_custom_property "X-WR-TIMEZONE", "Asia/Tokyo"
    # How often to ask again, for those that listen.
    calendar.append_custom_property "X-PUBLISHED-TTL", "PT6H"
    activities.each { calendar.add_event feed_event(it) }
    calendar.to_ical
  end

  # An application that knows this kind of address offers to subscribe.
  def feed_subscription_address = calendar_feed_url(protocol: "webcal")

  # The calendar of ours at Google, which changes at once there. Google reads one from elsewhere only a few
  # times a day.
  def google_calendar_address
    ours = ServiceKeys.find(:google_public_calendar_id) if part_on?(:calendars)
    "https://calendar.google.com/calendar/r?#{{cid: ours || feed_subscription_address}.to_query}"
  end

  # Of one day, or of its first.
  def calendar_time(activity)
    from, to = activity.starts_at, activity.ends_at
    t "public.activities.from_to", from: l(from, format: :hour), to: l(to, format: (from.to_date == to.to_date) ? :hour : :default)
  end

  private

  def feed_event(activity)
    Icalendar::Event.new.tap do |event|
      address = site_address(I18n.locale, activity.path)
      title = activity.live_edition(I18n.locale).name
      # Its own default is the moment of the answer, and every copy would be another.
      event.dtstamp = event.last_modified = feed_time(activity.updated_at)
      event.uid = "#{activity.id}@casal.tokyo"
      event.dtstart = feed_time(activity.starts_at)
      event.dtend = feed_time(activity.ends_at)
      event.summary = activity.cancelled? ? t("public.calendar_feeds.cancelled", title:) : title
      event.status = activity.cancelled? ? "CANCELLED" : "CONFIRMED"
      event.location = "#{activity.venue.name}, #{activity.venue.address}" if activity.venue
      event.description = t("public.calendar_feeds.more", address:)
      event.url = address
    end
  end

  def feed_time(time) = Icalendar::Values::DateTime.new(time.utc.to_datetime, "tzid" => "UTC")
end
