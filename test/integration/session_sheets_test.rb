require "test_helper"
require "support/patufets"
require "support/query_count"
require "support/signing_up"

class SessionSheetsTest < ActionDispatch::IntegrationTest
  include Patufets
  include QueryCount
  include SigningUp

  setup { two_weeks_before_the_session }

  test "a family pays 3,000 yen for two of its children, and both are on the sheet with their age of that day, allergies and photos" do
    assert_equal 3_000, session_confirmed(@pau, @nil).total
    open_sheet

    assert_select "#people li", 2
    assert_select "#people li", /Nil Inventat, 8 anys\s+No li feu fotos/
    assert_select "#people li", /Pau Inventat, 5 anys\s+Al·lèrgies i comentaris: Cacauets\s+Pot sortir a les fotos/
    assert_no_match(/Laia|Mercè|Persona Prova|@example|090-|2018|2021/, css_select("main").text)
    assert_equal [["Dolors", @nil], ["Dolors", @pau]], AccessRecord.all.map { [it.who, it.child] }.sort_by { it.last.name }
    assert_equal "no-store", response.headers["Cache-Control"][/no-store/]

    get session_sheet_path(secret: @link.secret, locale: :ja)
    assert_select "#people li", /写真を撮らないでください/
  end

  test "it says what the family says now, and the age of the day to which the session moved" do
    session_confirmed @pau, @nil
    @pau.update! allergies: "Ous", photos_allowed: false
    @session.reload.update! starts_at: Time.zone.local(2027, 1, 31, 10), ends_at: Time.zone.local(2027, 1, 31, 12)
    open_sheet

    assert_select "#people li", /Pau Inventat, 5 anys.*Ous\s+No li feu fotos/m
    assert_select "#people li", /Nil Inventat, 9 anys/
  end

  test "who did not sign in is there too, whoever waits or cancelled is not, and nobody answers for what was not said" do
    @session.rates.create!(category: "adult", price: 0)
    @session.reload.update! asks: %w[allergies children photos]
    guest = booking(activity: @session, minors: 1, adults: 1, people: [{category: "adult", name: "Gran Prova", photos_allowed: true}, {category: "minor", name: "Aina Convidada", age: 7, allergies: "Llet"}])
    assert guest.take_places, guest.errors.full_messages.to_s
    open_sheet
    assert_select "#people", 0

    assert guest.confirm(way_to_pay: "cash", seen: guest.total)
    session_confirmed(@pau).cancel
    open_sheet
    assert_equal ["Aina Convidada, 7 anys", "Gran Prova"], css_select("#people h2").map { it.text.squish }
    assert_select "#people li", /Aina Convidada.*Llet\s+No li feu fotos/m
    assert_equal 2, PersonalLink::Opening.count
  end

  test "it says to ask first when somebody refused photos with the address of the booking" do
    booking = session_confirmed @pau
    PhotoRefusal.create!(name: "Una Altra", email_address: booking.email_address, source: "photo_page")
    open_sheet

    assert_select "#people li", /Algú d'aquesta inscripció no vol sortir a les fotos/
    assert_no_match(/Una Altra|Pot sortir/, css_select("main").text)
  end

  test "it stops the day after, also when the session moves, and each opening is written down" do
    session_confirmed @pau
    open_sheet
    travel_to Time.zone.local(2027, 1, 24, 23, 59)
    get @sheet
    assert_response :success
    travel_to Time.zone.local(2027, 1, 25)
    get @sheet
    assert_response :not_found
    assert_equal 2, @link.openings.count

    travel_to Time.zone.local(2027, 1, 20)
    @session.reload.update! starts_at: Time.zone.local(2027, 1, 22, 10), ends_at: Time.zone.local(2027, 1, 22, 12)
    travel_to Time.zone.local(2027, 1, 23)
    get @sheet
    assert_response :not_found

    @session.reload.update! starts_at: Time.zone.local(2027, 1, 30, 10), ends_at: Time.zone.local(2027, 1, 30, 12)
    get @sheet
    assert_response :not_found, "a link that has ended does not come back"
  end

  test "a link can still be cancelled when the session has left its term" do
    open_sheet
    @session.reload.update! term: nil
    sign_in members(:anna)
    get gestio_activity_guest_list_path(@session)
    assert_select "#sheet input[name=person]", 0
    delete css_select("#sheet form[action*=llistes]").first["action"]
    get @sheet
    assert_response :not_found
  end

  test "a member makes the link, sees when it was opened, and stops it before" do
    session_confirmed @pau
    sign_in members(:anna)
    list = gestio_activity_guest_list_path(@session)
    post gestio_activity_sheet_links_path(@session), params: {person: " "}
    follow_redirect!
    assert_select "[role=alert]:not([hidden])", /Escriu per a qui/
    post gestio_activity_sheet_links_path(@session), params: {person: "Dolors"}
    get list
    address = css_select("#sheet input[readonly]").sole["value"]
    assert_select "#sheet", /24 de gener de 2027/

    get URI(address).request_uri
    assert_select "#people li", 1
    get list
    assert_select "#openings li", /10 de gen.*Dolors/
    delete css_select("#sheet form[action*=llistes]").first["action"]
    get URI(address).request_uri
    assert_response :not_found
  end

  test "it names nobody once the session is cancelled, and a link for another task opens nothing" do
    session_confirmed @pau
    @session.reload.cancel by: members(:anna)
    open_sheet
    assert_select "main", /s'ha cancel·lat/
    assert_no_match(/Pau/, response.body)
    assert_empty AccessRecord.all

    other = PersonalLink.create!(task: "preview", subject: @session, person: "Dolors", expires_at: 1.day.from_now, added_by: members(:anna))
    [{}, {secret: other.secret}, {secret: booking_link}].each do |params|
      get session_sheet_path(params)
      assert_response :not_found
    end
  end

  test "a longer list asks no more of the database" do
    session_confirmed @pau
    open_sheet
    one = queries { get @sheet }
    session_confirmed @laia, @nil, by: contacts(:jordi)

    assert_operator queries { get @sheet }, :<=, one + 2, "two more children leave two more records of who read them"
  end

  private

  def open_sheet
    @link = @session.reload.sheet_links.create!(person: "Dolors", expires_at: @session.sheet_ends_at, added_by: members(:anna))
    @sheet = session_sheet_path(secret: @link.secret)
    get @sheet
    assert_response :success
  end

  def booking_link = Booking.first.secret
end
