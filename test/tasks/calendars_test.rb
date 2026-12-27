require "test_helper"
require "rake"

class CalendarsTaskTest < ActiveSupport::TestCase
  setup { Rails.application.load_tasks unless Rake::Task.task_defined?("calendars:try") }

  test "the trial goes through every step in both calendars and leaves nothing" do
    output = StringIO.new

    assert CalendarTrial.run(output:, pause: 0)
    assert_match(/^public, which Google calls “Calendari inventat”:$/, output.string)
    assert_equal 22, output.string.scan("ok:").size
    assert_equal %w[board public], Fake::GoogleCalendarGateway.calendars.keys.sort
    assert_empty %w[public board].flat_map { Fake::GoogleCalendarGateway.shown it }
  end

  test "a trial that fails says why, and removes its event" do
    keep = Fake::GoogleCalendarGateway.instance_method(:keep)
    Fake::GoogleCalendarGateway.define_method(:keep) { |events, body| keep.bind_call(self, events, body.merge("summary" => "x")) }
    output = StringIO.new

    assert_not CalendarTrial.run(output:, pause: 0)
    assert_equal 2, output.string.scan("FAILED: Google has").size
    assert_empty Fake::GoogleCalendarGateway.shown("public")
  ensure
    Fake::GoogleCalendarGateway.define_method :keep, keep
  end

  test "a trial that breaks removes its event too" do
    keep = Fake::GoogleCalendarGateway.instance_method(:keep)
    Fake::GoogleCalendarGateway.define_method(:keep) { |events, body| keep.bind_call(self, events, body) && raise(JSON::ParserError) }

    assert_raises(JSON::ParserError) { CalendarTrial.run(output: StringIO.new, pause: 0) }
    assert_equal "cancelled", Fake::GoogleCalendarGateway.calendars["public"].values.sole["status"]
  ensure
    Fake::GoogleCalendarGateway.define_method :keep, keep
  end

  test "the same calendar in both keys is refused" do
    output = with_keys(google_service_account: "{}", google_public_calendar_id: "a@example.com", google_board_calendar_id: "a@example.com") do
      capture_io { assert_raises(SystemExit) { Rake::Task["calendars:try"].execute } }
    end

    assert_includes output.last, "the same calendar"
  end

  test "without the keys nothing is asked, and never the stand-in" do
    output = with_keys { capture_io { assert_raises(SystemExit) { Rake::Task["calendars:try"].execute } } }

    assert_includes output.last, "google_public_calendar_id"
    assert_empty Fake::GoogleCalendarGateway.sent
    assert_not Rails.configuration.x.live_services
  end
end
