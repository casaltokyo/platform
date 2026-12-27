require "application_system_test_case"

class AccessSystemTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  test "a member signs in with the code, typed in the window that asked for it, and signs out" do
    visit gestio_incidents_path
    ask_for_code "anna@example.com"
    fill_in "Codi de sis xifres", with: Fake::PostmarkGateway.sent.last[:mail].subject[/\d{6}/]
    click_on "Entra"
    click_on "Ara no"

    assert_selector "h1", text: "Incidències"
    open_from_menu "Configuració", "El meu compte"
    click_on "Surt"
    assert_text "Has sortit."
  end

  test "a member signs in with the link of the mail" do
    visit sign_in_path
    ask_for_code "anna@example.com"
    visit Fake::PostmarkGateway.sent.last[:mail].text_part.decoded[%r{https?://[^/]+(/\S+)}, 1]
    click_on "Entra"
    click_on "Ara no"

    assert_selector "h1", text: "Inici"
  end

  test "an address typed in full width gets its code, and one without its @ stays in the form" do
    visit sign_in_path
    fill_in "Adreça electrònica", with: "anna"
    click_on "Envia'm un codi"
    assert_selector "input[name=email]:invalid"

    ask_for_code "ａｎｎａ＠example.com"
    assert_equal ["anna@example.com"], Fake::PostmarkGateway.sent.last[:mail].to
  end

  test "a member removes another one" do
    sign_in members(:anna)
    visit gestio_members_path
    accept_confirm { click_on "Treu" }

    assert_text "Bernat Prova ja no pot entrar"
    assert_selector "h2", text: "Baixes"
  end

  private

  def ask_for_code(email)
    perform_enqueued_jobs do
      fill_in "Adreça electrònica", with: email
      click_on "Envia'm un codi"
      assert_selector "h1", text: "Escriu el codi"
    end
  end
end
