require "application_system_test_case"
require "support/contrast"
require "support/patufets"
require "support/sent_photos"

class FamilyDeletionSystemTest < ApplicationSystemTestCase
  include Contrast
  include Patufets
  include SentPhotos

  teardown { page.current_window.resize_to 1280, 900 }

  test "a parent asks for a code, reads what happens and deletes everything, on a phone" do
    two_weeks_before_the_session
    booking = session_confirmed(@pau)
    assert booking.money_came(way: "cash", received_at: Time.current, seen: booking.total, by: members(:anna))
    sign_in identities(:merce), created_at: 1.hour.ago
    page.current_window.resize_to 390, 844
    visit "/compte/familia"
    click_on "Esborra les nostres dades"
    looks_right "code"
    perform_enqueued_jobs do
      click_on "Envia'm un codi"
      assert_selector "h1", text: "Escriu el codi"
    end
    fill_in "Codi de sis xifres", with: Fake::PostmarkGateway.sent.last[:mail].subject[/\d{6}/]
    within("main") { click_on "Entra", match: :first }

    assert_selector "h1", text: "Esborra les nostres dades"
    assert_text "Et tornarem"
    looks_right "phone"
    page.current_window.resize_to 1280, 900
    looks_right "computer"
    visit "/ja/compte/familia/baixa"
    page.current_window.resize_to 390, 844
    looks_right "ja-phone"

    visit "/compte/familia/baixa"
    accept_confirm { click_on "Esborra", exact: true }
    assert_text "s'esborraran quan s'acabi"
    assert_empty Child.where(id: @pau.id)
  end

  private

  def looks_right(name)
    assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, evaluate_script("window.innerWidth"), name
    assert_readable
  end
end
