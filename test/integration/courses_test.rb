require "test_helper"
require "support/sample_bookings"

class CoursesTest < ActionDispatch::IntegrationTest
  include SampleBookings

  setup do
    LegalText.write_missing
    @course = activities(:chestnuts)
    @course.update! kind_name: "course", pay_later: %w[cash]
  end

  test "the page says the minimum, until when it is decided, and that it goes ahead" do
    get "/activitats/castanyada-2126"
    assert_select "#inscripcio p", "El curs es fa si hi ha com a mínim 2 alumnes el #{I18n.l @course.decided_at, format: :long, locale: :ca}. Si no, no es fa i et tornem tot l'import."

    @course.rates.each { it.update! price: 0 }
    get activity_path(slug: "castanyada-2126")
    assert_select "#inscripcio p", /com a mínim 2 alumnes.*t'avisem per correu/
    assert_select "#inscripcio p", {text: /et tornem tot/, count: 0}
    get "/ja/activitats/castanyada-2126"
    assert_select "#inscripcio p", /最少催行人数は2名です/

    @course.update! goes_ahead_at: Time.current
    get "/activitats/castanyada-2126"
    assert_select "#inscripcio p", "Ja hi ha prou alumnes. El curs es fa."
  end

  test "whoever has a place reads the minimum in their booking" do
    get booking_path(secret: confirmed.secret)
    assert_response :success
    assert_select "main", /Mínim d'alumnes\s+El curs es fa si hi ha com a mínim 2 alumnes/
  end

  test "the board sees how many pupils there are and changes the minimum" do
    confirmed
    sign_in members(:anna)
    get gestio_activity_text_path(@course, "ca")
    assert_select "#course", /Alumnes confirmats: 1. Mínim: 2./
    assert_select "input[name='record[fewest]'][value='2']"

    save fewest: 4
    assert_equal 4, @course.reload.fewest
    save fewest: 26
    assert_response :unprocessable_content
    assert_select "#fewest-errors", /no pot ser més gran/
  end

  test "a price that the law does not allow for so long is refused with the reason" do
    sign_in members(:anna)
    save ends_at: @course.starts_at + 3.months, rates_attributes: {"0" => {id: rates(:chestnuts_adult).id, category: "adult", price: 50_001}}
    assert_response :unprocessable_content
    assert_select "#rates-errors", Regexp.new(Regexp.escape(LongContract.refusal.first(40)))
    assert_equal 3000, rates(:chestnuts_adult).reload.price
  end

  test "a member who notes cash of a course that was called off reads that it goes back" do
    pupil = confirmed
    travel_to @course.course_decision.due_at
    look_for_unfinished_work
    sign_in members(:anna)
    post gestio_payments_path, params: {booking_id: pupil.id, seen: pupil.total, amount: pupil.total, way: "cash", received_at: Date.current.to_s}
    follow_redirect!
    assert_select "[role=status]", /Com que el curs no es fa, la devolució ja és a «Devolucions»/
  end

  test "another kind says nothing of a minimum" do
    @course.update! kind_name: "paid"
    get "/activitats/castanyada-2126"
    assert_select "#inscripcio p"
    assert_no_match "com a mínim", response.body
    sign_in members(:anna)
    get gestio_activity_text_path(@course, "ca")
    assert_select "input[name='record[places]']"
    assert_select "input[name='record[fewest]']", 0
  end

  private

  def save(**record)
    patch gestio_activity_path(@course), params: {settings_read: @course.reload.settings_read, path: "castanyada-2126", text_language: "ca", record:}
  end
end
