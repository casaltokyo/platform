namespace :calendars do
  desc "Try the two real calendars of Google with one invented event, which is removed at the end (needs the keys)"
  task try: :environment do
    # Also away from the server: the stand-in would prove nothing.
    before = Rails.configuration.x.live_services
    Rails.configuration.x.live_services = true
    missing = ServiceKeys.missing(GoogleCalendarGateway.keys)
    abort "Nothing was asked. Missing keys: #{missing.join ", "}" if missing.any?
    abort "Nothing was asked. The two keys have the same calendar." if ServiceKeys[:google_public_calendar_id] == ServiceKeys[:google_board_calendar_id]
    abort "Not everything worked." unless CalendarTrial.run
  ensure
    Rails.configuration.x.live_services = before
  end
end
