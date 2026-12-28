require "test_helper"

class CalendarsTest < ActionDispatch::IntegrationTest
  FEEDS = {"ca" => "/calendari.ics", "ja" => "/ja/calendari.ics"}

  setup { @activity = activities(:chestnuts) }

  test "a calendar application reads the right hour, wherever it is" do
    event = feed("/calendari.ics").events.find { it.summary == "Castanyada" }

    assert_match(/^DTSTART:21261101T070000Z\r\nDTEND:21261101T130000Z\r$/, response.body)
    assert_equal Time.new(2126, 11, 1, 16, 0, 0, "+09:00"), event.dtstart.to_time
    assert_equal Time.new(2126, 11, 1, 8, 0, 0, "+01:00"), event.dtstart.to_time
    assert_equal Time.new(2126, 11, 1, 22, 0, 0, "+09:00"), event.dtend.to_time
  end

  test "the feed says what, where and at which address, in each language" do
    {"ca" => ["Castanyada", "Sala del Parc", "Més informació: http://www.example.com/activitats/castanyada-2126", "Casal Català Tokyo"],
     "ja" => ["焼き栗の会", "公園ホール", "詳細はこちら：http://www.example.com/ja/activitats/castanyada-2126", "カザル・東京カタルーニャ会"]}.each do |language, (title, venue, description, name)|
      calendar = feed(FEEDS[language])
      event = calendar.events.find { it.uid == "#{@activity.id}@casal.tokyo" }

      assert_equal "text/calendar; charset=utf-8", response.headers["content-type"]
      assert_equal [title, "#{venue}, #{venues(:hall).address}", description], [event.summary, event.location, event.description]
      assert_equal description[/http.*/], event.url.to_s
      assert_equal name, calendar.custom_property("x_wr_calname").first
      assert_operator response.body.lines("\r\n", chomp: true).map(&:bytesize).max, :<=, 75
    end
  end

  test "the feed has what the lists show in its language, and nothing of the board" do
    travel_to Time.zone.local(2026, 12, 28)
    assert_equal ["Passejada d'hivern", "Castanyada", "El cos i els castells", "Sopar de germanor"], feed("/calendari.ics").events.map { it.summary.to_s }
    assert_equal %w[冬の散歩 焼き栗の会 体と人間の塔], feed("/ja/calendari.ics").events.map { it.summary.to_s }

    @activity.update! hidden_at: Time.current
    assert_not_includes feed("/calendari.ics").events.map { it.summary.to_s }, "Castanyada"
  end

  test "a cancelled activity says so until its day has passed" do
    @activity.cancel by: members(:anna)
    {"ca" => "Anul·lada: Castanyada", "ja" => "【中止】焼き栗の会"}.each do |language, title|
      event = feed(FEEDS[language]).events.find { it.uid == "#{@activity.id}@casal.tokyo" }
      assert_equal [title, "CANCELLED"], [event.summary, event.status]
    end

    travel_to @activity.ends_at
    assert_no_match(/Castanyada/, get("/calendari.ics") && response.body)
  end

  test "the feed is stored like a page, is the same each time, and a change purges it" do
    get "/calendari.ics"
    first = response.body
    assert_equal "max-age=0, public, s-maxage=86400", response.headers["cache-control"]
    tags = response.headers["cache-tag"].split(",")

    travel 1.hour
    get "/calendari.ics", headers: {"Accept" => "text/html"}
    assert_equal first, response.body

    EdgePurge.delete_all
    @activity.update! starts_at: @activity.starts_at + 1.hour
    assert_not_empty EdgePurge.pluck(:tag).map { "t-#{it}" } & tags
  end

  test "an event of the feed says when what it shows last changed" do
    [-> { @activity.update! starts_at: @activity.starts_at + 1.hour }, -> { venues(:hall).update! address: "東京都見本区2" },
      -> { @activity.move_to "/activitats/castanyes" },
      -> { @activity.save_draft("ca", seen: @activity.newest_edition("ca").mark, by: members(:anna), title: "Torrada", blocks: []).publish(by: members(:anna)) }].each do |change|
      travel 1.hour
      change.call
      event = feed("/calendari.ics").events.find { it.uid == "#{@activity.id}@casal.tokyo" }
      assert_equal Time.current.to_i, event.last_modified.to_time.to_i
      assert_equal event.last_modified, event.dtstamp
    end
  end

  test "the feed needs neither the part of Google nor that of the activities, and has none while those are off" do
    %i[calendars activities].each { Part[it].switch_off }
    assert_empty feed("/calendari.ics").events
    get "/calendari"
    assert_response :not_found

    Part[:activities].switch_on
    assert_not_empty feed("/calendari.ics").events
    assert_empty Fake::GoogleCalendarGateway.sent
  end

  test "the page lists the next activities by month, in each language" do
    {"/calendari" => ["Calendari", ["novembre de 2126", "desembre de 2126"], ["Castanyada", "El cos i els castells", "Sopar de germanor"], "dv., 1 de nov."],
     "/ja/calendari" => ["イベント・カレンダー", ["2126年11月"], ["焼き栗の会", "体と人間の塔"], "11月1日(金)"]}.each do |path, (title, months, titles, day)|
      get path
      assert_select "h1", title
      assert_equal months, css_select("main section[aria-labelledby^=m] h2").map(&:text)
      assert_equal titles, css_select("main section[aria-labelledby^=m] li a").map(&:text)
      assert_select "time", day
      assert_select "main li span", "16:00#{path.start_with?("/ja") ? "〜" : " – "}22:00"
    end
  end

  test "an activity that was cancelled says so in the page, and an empty calendar too" do
    @activity.cancel by: members(:anna)
    get "/calendari"
    assert_select "main li", /Castanyada.*s'ha anul·lat/m

    Activity.update_all hidden_at: Time.current
    get "/calendari"
    assert_select "main p", "Ara mateix no hi ha cap activitat anunciada en català."
  end

  test "the page offers the feed of its language, and the calendar of Google when there is one" do
    {"/calendari" => "www.example.com/calendari.ics", "/ja/calendari" => "www.example.com/ja/calendari.ics"}.each do |path, feed|
      get path
      assert_select "a[href='webcal://#{feed}']"
      assert_select "code", "http://#{feed}"
      assert_select "a[href='https://calendar.google.com/calendar/r?#{{cid: "webcal://#{feed}"}.to_query}']"
    end

    with_keys(google_public_calendar_id: "public@example.com", google_board_calendar_id: "board@example.com") do
      get "/calendari"
      assert_select "a[href='https://calendar.google.com/calendar/r?cid=public%40example.com']"
      assert_no_match(/board@|board%40/, response.body)
      Part[:calendars].switch_off
      get "/calendari"
      assert_select "a[href*='cid=webcal']"
    end
  end

  test "the workspace says how the calendars are and what was repaired" do
    sign_in members(:anna)
    GoogleCalendar.ask
    get "/gestio/calendaris"
    assert_select "#public", /d'aquí a un moment/

    GoogleCalendar.update_all state: "done", written_at: Time.zone.local(2027, 1, 10, 3, 1)
    GoogleCalendar.find_by!(name: "board").update! state: "failed"
    GoogleCalendar.find_by!(name: "public").repairs.create! repaired: [{title: "Castanyada", how: "changed"}, {title: nil, how: "removed"}]
    get "/gestio/calendaris"
    assert_select "#public", /Al dia des del 10 de gen., 03:01/
    assert_select "#board a[href='/gestio/incidencies']"
    assert_select "main li li", "«Castanyada» no era igual que aquí i s'ha corregit."
    assert_select "main li li", "«Sense títol» no hi havia de ser i s'ha tret."

    Part[:calendars].switch_off
    get "/gestio/calendaris"
    assert_select "#public", count: 0
    assert_select "main a[href='/gestio/parts']"
  end

  private

  def feed(path)
    get path
    assert_response :success
    Icalendar::Calendar.parse(response.body.dup.force_encoding("UTF-8")).sole
  end
end
