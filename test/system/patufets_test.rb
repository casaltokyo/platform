require "application_system_test_case"
require "support/contrast"
require "support/patufets"

class PatufetsTest < ApplicationSystemTestCase
  include Contrast
  include Patufets

  setup { two_weeks_before_the_session }
  teardown { page.current_window.resize_to 1280, 900 }

  test "a family finds the session in the programme, saves a child and signs up two, on a phone and on a computer" do
    {[390, 844] => :merce, [1280, 900] => :jordi}.each do |size, parent|
      page.current_window.resize_to(*size)
      Booking.find_each(&:cancel)
      visit "/patufets/programacio"
      assert_no_sideways_scroll
      assert_readable
      click_on "Hi vull venir: El cos i els castells"
      assert_text "Si ja heu desat les criatures"

      sign_in identities(parent)
      visit "/patufets/programacio"
      click_on "Hi vull venir: El cos i els castells"
      check "Pau Inventat, 5 anys"
      assert_no_sideways_scroll
      assert_readable
      click_on "Afegeix una criatura"
      fill_in "Nom", with: "Ona #{parent.capitalize}"
      find_field("Data de naixement").set Date.new(2020, 5, 1)
      find("input[name='child[photos_allowed]'][value=true]").choose
      check "consent" if has_css?("#consent", wait: 0)
      assert_no_sideways_scroll
      assert_readable
      click_on "Desa"

      assert_checked_field "Ona #{parent.capitalize}, 6 anys"
      check "Pau Inventat, 5 anys", allow_label_click: true
      find("turbo-frame#places input[type=submit], main form input[type=submit]", match: :first).click
      assert_selector "h2", text: "Qui ve"
      assert_no_sideways_scroll
      assert_readable
      check "consent" if has_css?("#consent", wait: 0)
      fill_in "booking[name]", with: "#{parent.capitalize} Prova"
      click_on I18n.t("open.bookings.form.next", locale: :ca)

      assert_selector "dd", text: /\A3\.000 ¥\z/
      assert_equal ["held", ["Ona #{parent.capitalize}", "Pau Inventat"]], Booking.held.sole.then { [it.state, it.attendees.map(&:name).sort] }
      visit "/compte/familia"
      assert_no_sideways_scroll
      assert_readable
      page.driver.browser.manage.delete_all_cookies
    end
  end

  private

  # The colours go from side to side, also below the scroll bar.
  def assert_no_sideways_scroll = assert_operator(evaluate_script("document.documentElement.scrollWidth"), :<=, evaluate_script("window.innerWidth"))
end
