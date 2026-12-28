require "application_system_test_case"
require "support/contrast"
require "support/newsletter_readers"
require "support/patufets"

class FamilyMessagesTest < ApplicationSystemTestCase
  include Contrast
  include NewsletterReaders
  include Patufets

  setup { two_weeks_before_the_session }
  teardown { page.current_window.resize_to 1280, 900 }

  test "a member sends the calendar and gives the teacher a list, which opens on a phone, and somebody of a family stops the mails" do
    contacts(:jordi).update! language: "ca"
    session_confirmed @pau, @nil
    sign_in members(:anna)
    {phone: [390, 844], computer: [1280, 900]}.each do |device, size|
      page.current_window.resize_to(*size)
      visit "/gestio/patufets/#{@session.term.id}"
      click_on "Prepara el calendari"
      assert_selector "#families textarea[lang=ca]", text: /El cos i els castells.*programacio\z/m
      looks_right "calendar-#{device}"
      click_on "Copia el text: Català"
      assert_text "Copiat."

      visit "/gestio/activitats/#{@session.id}/llista"
      fill_in "Per a qui és", with: "Dolors #{device}"
      click_on "Fes l'enllaç"
      assert_text "L'enllaç per a Dolors #{device} ja està fet"
      looks_right "links-#{device}"
      visit session_sheet_path(secret: @session.sheet_links.order(:id).last.secret)
      assert_text "Pau Inventat, 5 anys"
      looks_right "sheet-#{device}"
      visit family_messages_stop_path(secret: identities(:merce).family_messages_secret)
      click_on "No els vull rebre"
      assert_text "No t'enviarem ni el calendari"
      looks_right "stop-#{device}"
      click_on "Els vull tornar a rebre"
      assert_button "No els vull rebre"
    end
  end

  private

  def looks_right(name)
    assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, evaluate_script("window.innerWidth"), name
    assert_readable
  end
end
