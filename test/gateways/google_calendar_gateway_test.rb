require "test_helper"

class GoogleCalendarGatewayTest < ActiveSupport::TestCase
  EVENTS = "https://www.googleapis.com/calendar/v3/calendars/public%40example.com/events"
  KEYS = {google_public_calendar_id: "public@example.com", google_board_calendar_id: "board@example.com",
          google_service_account: {client_email: "platform@example.com", private_key: OpenSSL::PKey::RSA.new(2048).to_pem}.to_json}
  ID = "0190a0b0c0d07e0f8a0b0c0d0e0f0a0b"
  EVENT = CalendarEvent.new(id: ID, title: "Castanyada", starts: Time.utc(2027, 11, 1, 7), ends: Time.utc(2027, 11, 1, 13))

  setup do
    @token = stub_request(:post, "https://oauth2.googleapis.com/token").to_return body: {access_token: "token"}.to_json
  end

  test "it asks for the events only, and signs in as the service account" do
    stub_request(:get, /events/).to_return body: {items: []}.to_json
    google { it.events "public" }

    assert_requested(:post, "https://oauth2.googleapis.com/token") do |request|
      claims = URI.decode_www_form(request.body).to_h.fetch("assertion").split(".").second
      assert_equal "https://www.googleapis.com/auth/calendar.events", JSON.parse(Base64.urlsafe_decode64(claims))["scope"]
    end
  end

  test "a calendar is read to its last page, without what is not ours" do
    stub_request(:get, EVENTS).with(query: {maxResults: 2500}, headers: {"Authorization" => "Bearer token"}).to_return body: {nextPageToken: "p", items: [
      {id: ID, status: "confirmed", summary: "Castanyada", start: {dateTime: "2027-11-01T16:00:00+09:00", timeZone: "Asia/Tokyo"}, end: {dateTime: "2027-11-01T22:00:00+09:00"}, etag: "\"1\""},
      # One day of a series that somebody cancelled has no times.
      {id: "4gbvk1c5p0q7k3h2m9n8r6s5t4_20270101", status: "cancelled"}
    ]}.to_json
    stub_request(:get, EVENTS).with(query: {maxResults: 2500, pageToken: "p"}).to_return body: {items: [
      {id: "festiu20270101", status: "confirmed", summary: "Festiu", start: {date: "2027-01-01"}, end: {date: "2027-01-02"}}
    ]}.to_json

    assert_equal [EVENT, CalendarEvent.new(id: "festiu20270101", title: "Festiu", starts: Date.new(2027, 1, 1), ends: Date.new(2027, 1, 2))], google { it.events "public" }
  end

  test "it gives the name of a calendar" do
    stub_request(:get, EVENTS).with(query: {maxResults: 1}).to_return body: {summary: "Activitats", items: []}.to_json

    assert_equal "Activitats", google { it.title "public" }
  end

  test "with the same calendar in both keys nothing is asked" do
    on_the_server(**KEYS, google_board_calendar_id: KEYS[:google_public_calendar_id]) do
      gateway = GoogleCalendarGateway.current(part: nil)
      [-> { gateway.events "board" }, -> { gateway.write "board", EVENT, there: false }, -> { gateway.remove "public", EVENT }].each do |call|
        assert_match(/mateix calendari/, assert_raises(ApplicationGateway::Refused, &call).message)
      end
    end
    assert_not_requested :any, /googleapis/
  end

  test "a new event is inserted with its identifier" do
    request = stub_request(:post, EVENTS).with(body: EVENT.to_google).to_return body: "{}"
    google { it.write "public", EVENT, there: false }

    assert_requested request
  end

  test "one whose identifier is taken is updated instead" do
    stub_request(:post, EVENTS).to_return status: 409, body: error("duplicate", 409)
    update = stub_request(:put, "#{EVENTS}/#{ID}").with(body: EVENT.to_google).to_return body: "{}"
    google { it.write "public", EVENT, there: false }

    assert_requested update
  end

  test "one that is there is updated at once" do
    update = stub_request(:put, "#{EVENTS}/#{ID}").to_return body: "{}"
    google { it.write "public", EVENT, there: true }

    assert_requested update
  end

  test "an event is removed, and one that is gone already is no error" do
    [{status: 204}, {status: 410, body: error("deleted", 410)}, {status: 404, body: error("notFound", 404)}].each do |answer|
      request = stub_request(:delete, "#{EVENTS}/#{ID}").to_return answer
      assert_nothing_raised { google { it.remove "public", EVENT } }
      assert_requested request
      WebMock.reset_executed_requests!
    end
  end

  test "an error of Google is told apart, without what the event says" do
    {[400, "invalid"] => GoogleCalendarGateway::NotAccepted, [403, "forbidden"] => ApplicationGateway::Refused, [403, "rateLimitExceeded"] => ApplicationGateway::Unavailable,
     [429, "rateLimitExceeded"] => ApplicationGateway::Unavailable, [503, "backendError"] => ApplicationGateway::Unavailable}.each do |(status, reason), expected|
      stub_request(:put, /events/).to_return(status:, body: error(reason, status))
      failure = assert_raises(ApplicationGateway::Failure) { google { it.write "public", EVENT, there: true } }
      assert_equal [expected, "www.googleapis.com: #{status} #{reason}"], [failure.class, failure.message]
    end
  end

  test "a calendar that is not shared with the account is refused" do
    stub_request(:get, /events/).to_return status: 404, body: error("notFound", 404)

    assert_raises(ApplicationGateway::Refused) { google { it.events "public" } }
  end

  test "the stand-in answers as Google does" do
    fake = GoogleCalendarGateway.current(part: nil)
    2.times { fake.write "public", EVENT, there: false }
    assert_equal [EVENT], fake.events("public")
    assert_equal %i[post post put get], Fake::GoogleCalendarGateway.sent.pluck(:call)

    2.times { fake.remove "public", EVENT }
    assert_empty fake.events("public")
    fake.write "public", EVENT, there: false
    assert_equal [EVENT], fake.events("public")
    assert_empty fake.events("board")
  end

  private

  def google(&) = on_the_server(**KEYS) { yield GoogleCalendarGateway.current(part: nil) }

  def error(reason, code) = {error: {code:, message: "Castanyada", errors: [{domain: "global", reason:, message: "Castanyada"}]}}.to_json
end
