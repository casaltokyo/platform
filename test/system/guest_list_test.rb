require "application_system_test_case"
require "support/sample_bookings"

class GuestListOnAPhoneTest < ApplicationSystemTestCase
  include SampleBookings

  setup do
    LegalText.write_missing
    @activity = activities(:chestnuts)
    @activity.update! asks: %w[allergies photos], pay_later: %w[cash]
    page.current_window.resize_to 390, 844
    sign_in members(:anna)
  end

  teardown { page.current_window.resize_to 1400, 1400 }

  test "at the door a member adds a family, and writes down the cash of somebody who comes" do
    confirmed name: "Zoè Prova", people: [{category: "adult", name: "Zoè Prova", allergies: "Cacauets", photos_allowed: false}]
    visit gestio_activity_guest_list_path(@activity)
    assert_selector "#owed", text: "3.000 ¥"
    assert_no_sideways_scroll
    find("#guests summary", text: "Apunta que s'ha rebut").click
    within("#guests form[action='#{gestio_payments_path}']") { click_on(class: "button") }
    assert_selector "[role=status]"
    assert_no_selector "#owed"
    assert_selector "#guests li", text: "Pagat (Efectiu)"

    click_on "Apunta algú"
    find_by_id("places-infant").select "1"
    assert_no_sideways_scroll
    click_on "Continua"
    fill_in "booking[name]", with: "Nora Prova"
    all("input[name$='[photos_allowed]'][type=checkbox]", count: 2).last.check
    choose "Ja ha pagat: Targeta, amb Square"
    assert_no_sideways_scroll
    click_on "Apunta-ho"
    assert_selector "#guests > li", count: 2
    assert_selector "#guests > li:first-child", text: "Nora Prova"
    assert_equal [nil, false], @activity.bookings.find_by!(added_by: members(:anna)).attendees.sort_by(&:category).map(&:photos_allowed)
    assert_no_sideways_scroll
  end

  private

  def assert_no_sideways_scroll = assert(evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth"))
end
