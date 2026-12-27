# Keeps events as Google does, and answers its errors. An event that was deleted stays as cancelled: its
# identifier cannot be used for a new one, and an update brings it back.
class Fake::GoogleCalendarGateway < GoogleCalendarGateway
  include Fake::Recorder

  # Identifiers of events that it does not accept.
  class_attribute :not_accepted, default: []

  class << self
    # By calendar and identifier, as Google writes them. A test changes one here as a person would there.
    def calendars = @_calendars ||= Hash.new { |calendars, name| calendars[name] = {} }

    def shown(calendar) = calendars[calendar.to_s].values.reject { it["status"] == "cancelled" }

    def reset
      super
      @_calendars = nil
      self.not_accepted = []
    end
  end

  private

  def calendar_id(calendar) = calendar

  def ask(request)
    calendar, id = request.uri.path.match(%r{/calendars/(\w+)/events(?:/(\w+))?\z}).captures
    body = JSON.parse(request.body) if request.body
    method = request.method.downcase.to_sym
    record(method, calendar:, id: id || body&.fetch("id"))
    send :"#{method}_event", self.class.calendars[calendar], id, body
  end

  def get_event(events, _id, _body) = {"summary" => "Calendari inventat", "items" => events.values.reject { it["status"] == "cancelled" }}

  def post_event(events, _id, body)
    refuse AlreadyThere, "409 duplicate" if events.key?(body["id"])
    keep events, body
  end

  def put_event(events, id, body)
    refuse NotThere, "404 notFound" unless events.key?(id)
    keep events, body
  end

  def delete_event(events, id, _body)
    refuse NotThere, "404 notFound" unless events.key?(id)
    refuse NotThere, "410 deleted" if events[id]["status"] == "cancelled"
    events[id]["status"] = "cancelled"
    nil
  end

  def keep(events, body)
    refuse NotAccepted, "400 invalid" if body["id"].in?(not_accepted)
    events[body["id"]] = body
  end

  def refuse(kind, answer) = raise(kind, "www.googleapis.com: #{answer}")
end
