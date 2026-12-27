require "test_helper"
require "rake"

class GoogleCalendarTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup { @activity = activities(:chestnuts) }

  test "a tentative activity is in the board's calendar only, marked as tentative" do
    write_calendars

    assert_equal ["Provisional: Una sorpresa", "tentative"], event("board", :secret).values_at("summary", "status")
    assert_nil event("public", :secret)

    activities(:secret).enter("save_the_date", by: members(:anna))
    write_calendars
    assert_equal ["Una sorpresa", "confirmed"], event("board", :secret).values_at("summary", "status")
    assert_equal "Una sorpresa / サプライズ", event("public", :secret)["summary"]
  end

  test "each calendar has what its readers may see" do
    write_calendars

    public_ones = Activity.where(ends_at: Time.zone.local(2026)..).where.not(id: activities(:secret, :board_meeting)).map { it.id.delete "-" }
    assert_equal 3, public_ones.size
    assert_equal public_ones.sort, ids("public")
    assert_equal [*public_ones, *activities(:secret, :board_meeting).map { it.id.delete "-" }].sort, ids("board").grep_v(/festiu/)
    assert_equal "Reunió de la junta", event("board", :board_meeting)["summary"]
  end

  test "an activity that ended before 2026 is in no calendar, and one that ended that year or later is" do
    kept, old = activities(:walk_0, :walk_1)
    kept.update! starts_at: Time.zone.local(2025, 12, 31, 22), ends_at: Time.zone.local(2026, 1, 1)
    old.update! starts_at: Time.zone.local(2025, 12, 31, 20), ends_at: Time.zone.local(2025, 12, 31, 23, 59)
    write_calendars

    %w[public board].each do |calendar|
      assert_includes ids(calendar), kept.id.delete("-")
      assert_not_includes ids(calendar), old.id.delete("-")
    end
  end

  test "an event says when, where and at which addresses, with the hour of Japan" do
    write_calendars

    assert_equal({
      "id" => @activity.id.delete("-"), "summary" => "Castanyada / 焼き栗の会", "status" => "confirmed",
      "description" => "Més informació: http://example.com/activitats/castanyada-2126\n詳細はこちら：http://example.com/ja/activitats/castanyada-2126",
      "location" => "Sala del Parc / 公園ホール, 〒000-0000 東京都見本区例町1-2-3",
      "start" => {"dateTime" => "2126-11-01T07:00:00Z", "timeZone" => "Asia/Tokyo"}, "end" => {"dateTime" => "2126-11-01T13:00:00Z", "timeZone" => "Asia/Tokyo"}
    }, event("public", :chestnuts))
    assert_equal "http://example.com/gestio/activitats/#{@activity.id}/textos/ca", event("board", :chestnuts)["description"]
    assert_equal ["Sopar de germanor", "Més informació: http://example.com/activitats/sopar-2126"], event("public", :dinner).values_at("summary", "description")
  end

  test "a draft does not reach the public calendar, and the board sees its title" do
    @activity.save_draft "ca", seen: @activity.newest_edition("ca").mark, by: members(:anna), title: "Castanyada secreta", blocks: []
    write_calendars

    assert_equal "Castanyada / 焼き栗の会", event("public", :chestnuts)["summary"]
    assert_equal "Castanyada secreta", event("board", :chestnuts)["summary"]
  end

  test "the board's calendar has the holidays of Japan, for the whole day" do
    write_calendars

    assert_equal({"id" => "festiu20270101", "summary" => "Festiu (元日)", "status" => "confirmed", "start" => {"date" => "2027-01-01"}, "end" => {"date" => "2027-01-02"}},
      google.calendars["board"]["festiu20270101"])
    assert_equal "festiu20260101", ids("board").grep(/festiu/).first
    assert_empty ids("public").grep(/festiu/)
  end

  test "written twice, an activity is one event, and the second time nothing is written" do
    write_calendars
    google.sent.clear
    GoogleCalendar.ask
    carry_out

    assert_equal [:get, :get], google.sent.pluck(:call)
  end

  test "a cancelled activity leaves both calendars, and comes back when it is taken up again" do
    write_calendars
    @activity.cancel by: members(:anna)
    carry_out
    assert_nil event("public", :chestnuts)
    assert_nil event("board", :chestnuts)

    @activity.take_up_again
    carry_out
    assert_equal "confirmed", event("public", :chestnuts)["status"]
    assert_equal "confirmed", event("board", :chestnuts)["status"]
  end

  test "a hidden activity leaves the public calendar, and one that is deleted leaves both" do
    write_calendars
    @activity.update! hidden_at: Time.current
    carry_out
    assert_nil event("public", :chestnuts)
    assert event("board", :chestnuts)

    activities(:secret).destroy!
    carry_out
    assert_equal "cancelled", google.calendars["board"][ActiveRecord::FixtureSet.identify(:secret, :string).delete("-")]["status"]
  end

  test "when Google wrote an event and its answer was lost, the next try goes on" do
    GoogleCalendar.ask
    due
    post = Fake::GoogleCalendarGateway.instance_method(:post_event)
    Fake::GoogleCalendarGateway.define_method(:post_event) { |*arguments| post.bind_call(self, *arguments) && raise(ApplicationGateway::Unavailable, "www.googleapis.com: Net::ReadTimeout") }
    calendar.carry_out
    Fake::GoogleCalendarGateway.define_method :post_event, post
    assert_equal [1, "pending"], [ids("public").size, calendar.state]

    travel 1.minute
    calendar.carry_out
    assert_equal ["done", 3], [calendar.state, ids("public").size]
    assert_empty Incident.all
  end

  test "a write that fails leaves an incident, and the check of the night repairs it and says so" do
    write_calendars
    google.not_accepted = [@activity.id.delete("-")]
    @activity.update! starts_at: @activity.starts_at + 1.hour
    activities(:dinner).update! starts_at: activities(:dinner).starts_at + 1.hour
    carry_out

    assert_equal %w[failed failed], GoogleCalendar.pluck(:state)
    assert_equal ["www.googleapis.com: 400 invalid"], Incident.unsolved.pluck(:reason).uniq
    assert_equal ["2126-11-01T07:00:00Z", "2126-12-05T10:00:00Z"], %i[chestnuts dinner].map { event("public", it)["start"]["dateTime"] }
    assert_empty CalendarRepair.all

    google.not_accepted = []
    night
    assert_equal "2126-11-01T08:00:00Z", event("public", :chestnuts)["start"]["dateTime"]
    assert_empty Incident.unsolved
    assert_equal [[{"title" => "Castanyada / 焼き栗の会", "how" => "changed"}]], calendar.repairs.map(&:repaired)
  end

  test "the check of the night puts right what somebody changed by hand, says it, and leaves what is not ours" do
    write_calendars
    theirs = {"id" => "4gbvk1c5p0q7k3h2m9n8r6s5t4", "summary" => "Dinar de la Mercè", "status" => "confirmed", "start" => {"date" => "2027-01-03"}, "end" => {"date" => "2027-01-04"}}
    google.calendars["public"][theirs["id"]] = theirs
    event("public", :chestnuts)["summary"] = "Castanyada!!"
    event("public", :walk)["status"] = "cancelled"
    left_over = {**event("public", :dinner), "id" => SecureRandom.uuid_v7.delete("-"), "summary" => "Sobrant"}
    google.calendars["public"][left_over["id"]] = left_over
    night

    assert_equal "Castanyada / 焼き栗の会", event("public", :chestnuts)["summary"]
    assert_equal "confirmed", event("public", :walk)["status"]
    assert_equal "cancelled", google.calendars["public"][left_over["id"]]["status"]
    assert_equal theirs, google.calendars["public"][theirs["id"]]

    repair = CalendarRepair.sole
    assert_equal [["Castanyada / 焼き栗の会", "changed"], ["Passejada d'hivern / 冬の散歩", "added"], ["Sobrant", "removed"]], repair.repaired.map { it.values_at "title", "how" }.sort
    assert_equal ["calendar_repair", repair], BoardNotice.sole.then { [it.kind, it.subject] }

    night
    assert_equal 1, CalendarRepair.count
  end

  test "each thing that a person can change in an event is put right" do
    write_calendars
    {"description" => "x", "location" => "x", "start" => {"dateTime" => "2126-11-01T15:00:00+09:00"}, "end" => {"dateTime" => "2126-11-01T23:00:00+09:00"},
     "status" => "tentative", "visibility" => "private", "recurrence" => ["RRULE:FREQ=WEEKLY"]}.each do |field, value|
      before = event("public", :chestnuts).dup
      event("public", :chestnuts)[field] = value
      night
      assert_equal before, event("public", :chestnuts), field
    end
  end

  test "what the check wrote before an error is said too" do
    write_calendars
    event("public", :chestnuts)["status"] = "cancelled"
    event("public", :dinner)["summary"] = "x"
    google.not_accepted = [activities(:dinner).id.delete("-")]
    night

    assert_equal "failed", calendar.state
    assert_equal ["added"], CalendarRepair.sole.repaired.pluck("how")
  end

  test "a change of the title, the place or the address reaches the calendars" do
    write_calendars
    [-> { venues(:hall).update! address: "東京都見本区2" }, -> { @activity.move_to "/activitats/castanyes" },
      -> { @activity.save_draft("ca", seen: @activity.newest_edition("ca").mark, by: members(:anna), title: "Torrada", blocks: []) && @activity.enter("recap", by: nil) }].each do |change|
      change.call
      assert_equal %w[pending pending], GoogleCalendar.pluck(:state)
      carry_out
    end

    assert_match(/東京都見本区2/, event("public", :chestnuts)["location"])
    assert_match(/castanyes/, event("public", :chestnuts)["description"])
    assert_equal "Torrada", event("board", :chestnuts)["summary"]
  end

  test "what is no activity, and a draft with the same title, ask for nothing" do
    write_calendars
    post = posts(:calcotada)
    post.save_draft "ca", seen: post.newest_edition("ca").mark, by: members(:anna), title: "Una altra", blocks: []
    post.update! hidden_at: Time.current
    assert_equal %w[done done], GoogleCalendar.pluck(:state)
    @activity.save_draft "ca", seen: @activity.newest_edition("ca").mark, by: members(:anna), title: "Torrada", blocks: []
    carry_out
    @activity.reload.save_draft "ca", seen: @activity.newest_edition("ca").mark, by: members(:anna), title: "Torrada", blocks: [{kind: "text", body: "<p>Hola</p>"}]

    assert_equal %w[done done], GoogleCalendar.pluck(:state)
  end

  test "a change while the calendars are being written is written after" do
    write_calendars
    GoogleCalendar.ask
    due
    row = calendar
    assert row.claim
    travel 1.second
    @activity.update! starts_at: @activity.starts_at + 1.hour
    row.finish

    assert_equal ["pending", 0], [row.state, row.attempts]
    carry_out
    assert_equal "2126-11-01T08:00:00Z", event("public", :chestnuts)["start"]["dateTime"]
    assert_equal "done", calendar.state
  end

  test "a change while a run fails is written after, without waiting for the night" do
    write_calendars
    GoogleCalendar.ask
    due
    row = calendar
    assert row.claim
    travel 1.second
    @activity.update! starts_at: @activity.starts_at + 1.hour
    row.give_back GoogleCalendarGateway::NotAccepted.new("www.googleapis.com: 400 invalid")

    assert_equal ["pending", 0], [calendar.state, calendar.attempts]
    assert_equal 1, Incident.unsolved.count
    carry_out
    assert_equal "2126-11-01T08:00:00Z", event("public", :chestnuts)["start"]["dateTime"]
    assert_empty Incident.unsolved
  end

  test "while Google refuses one event, a change of ours after the night is no repair" do
    write_calendars
    google.not_accepted = [activities(:dinner).id.delete("-")]
    activities(:dinner).update! starts_at: activities(:dinner).starts_at + 1.hour
    night
    assert_empty CalendarRepair.all
    @activity.update! starts_at: @activity.starts_at + 1.hour
    carry_out

    assert_equal "2126-11-01T08:00:00Z", event("public", :chestnuts)["start"]["dateTime"]
    assert_equal "failed", calendar.state
    assert_empty CalendarRepair.all
  end

  test "a check that Google did not answer is made by the next try" do
    write_calendars
    event("public", :chestnuts)["summary"] = "x"
    CalendarCheckJob.perform_now
    due
    google.fail_with ApplicationGateway::Unavailable.new("www.googleapis.com: 503")
    calendar.carry_out
    assert_empty CalendarRepair.all

    google.fail_with nil
    travel 1.minute
    calendar.carry_out
    assert_equal 1, CalendarRepair.count
  end

  test "a draft that is discarded leaves the board with the title of before" do
    @activity.save_draft "ca", seen: @activity.newest_edition("ca").mark, by: members(:anna), title: "Castanyada secreta", blocks: []
    write_calendars
    @activity.reload.discard_draft "ca", seen: @activity.newest_edition("ca").mark
    carry_out

    assert_equal "Castanyada", event("board", :chestnuts)["summary"]
  end

  test "each start of the server writes what is new, and it is no repair" do
    write_calendars
    google.calendars["board"].delete "festiu20270101"
    Rails.application.load_tasks unless Rake::Task.task_defined?("db:prepare")
    Rake::Task["db:prepare"].actions.last.call
    carry_out
    assert_not_includes ids("board"), "festiu20270101"
    travel 5.minutes
    carry_out

    assert_includes ids("board"), "festiu20270101"
    assert_empty CalendarRepair.all
  end

  test "a check that is asked for while the calendars are being written is made after" do
    write_calendars
    GoogleCalendar.ask
    due
    row = calendar
    assert row.claim
    travel 1.second
    GoogleCalendar.check
    row.send :work_and_finish
    event("public", :chestnuts)["summary"] = "x"
    carry_out

    assert_equal 1, CalendarRepair.count
  end

  test "a check that is asked for while a change waits is made too" do
    write_calendars
    GoogleCalendar.ask
    event("public", :chestnuts)["summary"] = "x"
    night

    assert_equal 1, CalendarRepair.count
  end

  test "a change of ours on the day after a check is no repair" do
    write_calendars
    night
    travel 1.hour
    @activity.update! starts_at: @activity.starts_at + 1.hour
    carry_out

    assert_equal "2126-11-01T08:00:00Z", event("public", :chestnuts)["start"]["dateTime"]
    assert_empty CalendarRepair.all
  end

  test "while the part is off Google is asked nothing, and switched on, it gets what is there" do
    Part[:calendars].switch_off
    @activity.update! starts_at: @activity.starts_at + 1.hour
    CalendarCheckJob.perform_now
    assert_empty GoogleCalendar.all

    Part[:calendars].switch_on
    Part[:calendars].switch_off
    carry_out
    assert_empty google.sent
    assert_empty Incident.all
    assert_equal [["done", nil]], GoogleCalendar.distinct.pluck(:state, :written_at)

    Part[:calendars].switch_on
    carry_out
    assert_equal 3, ids("public").size
    assert_equal 2, GoogleCalendar.where.not(written_at: nil).count
    assert_empty CalendarRepair.all
  end

  test "while visitors cannot open the activities, the public calendar is empty" do
    write_calendars
    Part[:activities].switch_off
    carry_out
    assert_empty ids("public")
    assert event("board", :chestnuts)

    Part[:activities].switch_on
    carry_out
    assert_equal 3, ids("public").size
  end

  test "nobody else's identifier looks like one of ours" do
    assert Activity.pluck(:id).all? { CalendarEvent.ours? it.delete("-") }
    %w[4gbvk1c5p0q7k3h2m9n8r6s5t4 _6tlnaqrle5p6cpb4dhmjohb8dpr62c0].push("#{@activity.id.delete "-"}_20270101").each { assert_not CalendarEvent.ours?(it), it }
  end

  private

  def google = Fake::GoogleCalendarGateway
  def calendar(name = "public") = GoogleCalendar.find_by!(name:)
  def ids(calendar) = google.shown(calendar).pluck("id").sort
  def event(calendar, activity) = google.shown(calendar).find { it["id"] == activities(activity).id.delete("-") }

  def due = travel(GoogleCalendar::GATHERS_FOR + 1.second)

  def carry_out
    due
    perform_enqueued_jobs(only: CarryOutJob) { GoogleCalendar.carry_out_unfinished }
  end

  def write_calendars
    GoogleCalendar.ask
    carry_out
  end

  def night
    CalendarCheckJob.perform_now
    carry_out
  end
end
