# The two calendars that somebody of the Casal owns and shares with the service account. Only events with an
# identifier of ours are read or written.
class GoogleCalendarGateway < GoogleGateway
  CALENDARS = "https://www.googleapis.com/calendar/v3/calendars"
  # The most that Google gives in one answer.
  IN_A_PAGE = 2500

  # Google has something against this event, and not against the others.
  NotAccepted = Class.new(ApplicationGateway::Refused)
  AlreadyThere = Class.new(ApplicationGateway::Refused)
  NotThere = Class.new(ApplicationGateway::Refused)

  ABOUT_THE_EVENT = {"400" => NotAccepted, "404" => NotThere, "409" => AlreadyThere, "410" => NotThere}

  self.keys = %i[google_board_calendar_id google_public_calendar_id google_service_account]
  self.scope = "https://www.googleapis.com/auth/calendar.events"

  def events(calendar)
    events, page = [], nil
    loop do
      answer = ask(Net::HTTP::Get.new(address(calendar, maxResults: IN_A_PAGE, pageToken: page)))
      events.concat answer["items"].select { CalendarEvent.ours? it["id"] }.map { CalendarEvent.from_google it }
      page = answer["nextPageToken"] or return events
    end
  end

  # The name that its owner gave it.
  def title(calendar) = ask(Net::HTTP::Get.new(address(calendar, maxResults: 1))).fetch("summary")

  # there says whether events gave it. Google remembers the identifier of one that was deleted, or that it
  # wrote without the answer reaching us, and the whole event is then written over that one.
  def write(calendar, event, there:)
    return update(calendar, event) if there

    begin
      ask json_request(address(calendar), event.to_google)
    rescue AlreadyThere
      update calendar, event
    end
  end

  def remove(calendar, event)
    ask Net::HTTP::Delete.new(address(calendar, event.id))
  rescue NotThere
    # Somebody was faster.
  end

  private

  def update(calendar, event) = ask(json_request(address(calendar, event.id), event.to_google, method: Net::HTTP::Put))

  def ask(request) = exchange_as_account(request).body.presence&.then { JSON.parse it }

  def failure_in(response, host) = super.then { |failure| ABOUT_THE_EVENT[response.code]&.new(failure.message) || failure }

  def address(calendar, id = nil, **query)
    path = [CALENDARS, ERB::Util.url_encode(calendar_id(calendar)), "events", id].compact.join("/")
    URI([path, query.compact.to_query.presence].compact.join("?"))
  end

  # With one calendar in both keys, everybody would read what is of the board.
  def calendar_id(calendar)
    raise Refused.because(:same_calendar) if ServiceKeys[:google_public_calendar_id] == ServiceKeys[:google_board_calendar_id]

    ServiceKeys[:"google_#{calendar}_calendar_id"]
  end
end
