# Tries the two real calendars with one invented event, two years from now, and says each step. The event is
# in the calendar for some seconds and is removed at the end, also after a failure. Nothing else is touched.
class CalendarTrial
  def self.run(output: $stdout, pause: 1)
    GoogleCalendar::NAMES.map { new(it, output:, pause:).run }.all?
  end

  def initialize(calendar, output:, pause:)
    @calendar = calendar
    @output = output
    @pause = pause
    starts = 2.years.from_now.utc.change(min: 0)
    @event = CalendarEvent.new(id: SecureRandom.uuid_v7.delete("-"), title: "Prova de la plataforma / テスト", description: "Més informació: https://example.com/a?b=1&c=2\n詳細はこちら：https://example.com/ja", location: "Sala, 〒000-0000 東京都", starts:, ends: starts + 2.hours)
  end

  def run
    gateway = GoogleCalendarGateway.current(part: nil)
    # With the two keys exchanged everything else would work, and the public one get what is of the board.
    @output.puts "#{@calendar}, which Google calls “#{gateway.title(@calendar)}”:"
    step("read") { gateway.events(@calendar) && true }
    step("a new event appears as it was written") { gateway.write(@calendar, @event, there: false) && shown?(gateway) }
    # As when the answer of the first time was lost.
    step("written again, it is not repeated") { gateway.write(@calendar, @event, there: false) && shown?(gateway) }
    @event = @event.with(title: "Prova canviada", location: nil, status: "tentative", starts: @event.starts + 1.day, ends: @event.ends + 1.day)
    step("it changes") { gateway.write(@calendar, @event, there: true) && shown?(gateway) }
    step("it can be private") { gateway.write(@calendar, @event.with(visibility: "private"), there: true) && found(gateway).visibility == "private" }
    step("and no longer is, without saying so") { gateway.write(@calendar, @event, there: true) && shown?(gateway) }
    @event = @event.with(starts: @event.starts.to_date, ends: @event.starts.to_date + 1)
    step("it can last a whole day") { gateway.write(@calendar, @event, there: true) && shown?(gateway) }
    step("it is removed") { remove(gateway) }
    step("removed again, nothing happens") { remove(gateway) }
    step("it comes back") { gateway.write(@calendar, @event, there: false) && shown?(gateway) }
    step("it is removed at the end") { remove(gateway) }
    true
  rescue ApplicationGateway::Failure => error
    @output.puts "  FAILED: #{error.message}"
    false
  ensure
    clean_up gateway
  end

  private

  def step(name)
    raise ApplicationGateway::Refused, "#{name}: no" unless yield

    @output.puts "  ok: #{name}"
    sleep @pause
  end

  def found(gateway) = gateway.events(@calendar).find { it.id == @event.id }

  def shown?(gateway)
    found = found(gateway)
    return true if found == @event

    raise ApplicationGateway::Refused, "Google has #{found.inspect} and not #{@event.inspect}"
  end

  def remove(gateway)
    gateway.remove @calendar, @event
    found(gateway).nil?
  end

  def clean_up(gateway)
    gateway&.remove @calendar, @event
  rescue ApplicationGateway::Failure => error
    @output.puts "  The event may still be there: #{error.message}"
  end
end
