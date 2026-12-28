require "application_system_test_case"
require "support/signing_up"

class BookingOnAPhoneTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper
  include SigningUp

  setup do
    LegalText.write_missing
    activities(:chestnuts).rates.each { it.update! price: 0 }
    page.current_window.resize_to 390, 844
  end

  teardown { page.current_window.resize_to 1400, 1400 }

  test "something free is booked, changed and cancelled on a phone in both languages" do
    %w[ca ja].each do |language|
      visit "#{"/ja" if language == "ja"}/activitats/castanyada-2126"
      scroll_to find("#sign_up")
      find_by_id("places-minor").select "2"
      assert_no_sideways_scroll
      find("turbo-frame#places input[type=submit]").click

      assert_field "booking[name]"
      fill_in "booking[name]", with: "Nora Prova"
      fill_in "booking[email_address]", with: "nora-#{language}@example.com"
      check "consent"
      assert_no_sideways_scroll
      find("form input[type=submit][value='#{I18n.t("open.bookings.form.next", locale: language)}']").click

      assert_selector "h1", text: I18n.t("open.bookings.show.titles.held", locale: language)
      assert_no_sideways_scroll
      click_on I18n.t("open.bookings.show.confirm_free", locale: language)
      assert_selector "h1", text: I18n.t("open.bookings.show.titles.confirmed", locale: language)

      perform_enqueued_jobs only: CarryOutJob
      page.driver.browser.manage.delete_all_cookies
      visit link_of(mails.last)
      assert_no_sideways_scroll
      all("input[name='pieces[]']", count: 3).last.check
      accept_confirm { click_on I18n.t("open.bookings.changes.take_out", locale: language) }
      assert_selector "input[name='pieces[]']", count: 2
      accept_confirm { click_on I18n.t("open.bookings.changes.cancel_all", locale: language) }
      assert_selector "h1", text: I18n.t("open.bookings.show.titles.cancelled", locale: language)
      assert_equal ["cancelled", 3], Booking.order(:created_at).last.then { [it.state, it.attendees.count] }
    end
  end

  test "the button that costs money shows all of its words on a small phone" do
    rates(:chestnuts_adult).update! price: 1_234_567
    page.current_window.resize_to 320, 700
    visit "/ja#{FORM}?places[adult]=10"
    fill_in "booking[name]", with: "Nora Prova"
    fill_in "booking[email_address]", with: "nora@example.com"
    check "consent"
    find("form input[type=submit][value='#{I18n.t("open.bookings.form.next", locale: :ja)}']").click

    button = find("form[action$='/confirmacio'] input[type=submit]")
    assert_includes button.value, "12,345,670円"
    assert_operator evaluate_script("arguments[0].scrollWidth - arguments[0].clientWidth", button), :<=, 0
    assert_no_sideways_scroll
  end

  test "changing the numbers in the form keeps what is written, and the key Enter goes on" do
    activities(:chestnuts).update! asks: %w[allergies]
    visit "#{FORM}?places[adult]=1"
    fill_in "booking[name]", with: "Nora Prova"
    find("summary").click
    find_by_id("places-adult").select "2"
    click_on I18n.t("open.bookings.form.update_numbers", locale: :ca)
    assert_selector "input[name*=allergies]", count: 2
    assert_field "booking[name]", with: "Nora Prova"

    check "consent"
    fill_in("booking[email_address]", with: "nora@example.com").send_keys :enter
    assert_selector "h1", text: I18n.t("open.bookings.show.titles.held", locale: :ca)
    assert_equal 2, Booking.sole.attendees.count
  end

  private

  def assert_no_sideways_scroll = assert(evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth"))
end
