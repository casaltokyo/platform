require "application_system_test_case"
require "support/sample_announcements"

class AnnouncementSystemTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper
  include SampleAnnouncements

  setup do
    # A change is saved after two seconds.
    Capybara.default_max_wait_time = 6
    Conversation.destroy_all
  end

  teardown do
    Capybara.default_max_wait_time = 2
    page.current_window.resize_to 1280, 900
  end

  test "a group sends its news from a phone, and a member translates it, approves it and finds it on the page" do
    page.current_window.resize_to 390, 844
    announcements(:concert).destroy!
    visit "/comunitat"
    assert_text "Ara mateix no hi ha cap anunci."
    page.scroll_to find("turbo-frame#announcement_request")
    {"Nom" => "Núria", "Cognom(s)" => "Inventada", "e-mail" => "nuria@example.com", "Entitat o grup" => "Llibreters Inventats", "Títol" => "Fira del llibre",
     "Text" => "Fem una fira de llibres.", "Enllaç (no cal)" => "example.com/fira"}.each { |field, value| fill_in field, with: value }
    fill_in "Últim dia", with: 1.month.from_now.to_date
    assert_no_sideways_scroll
    find("input[type=checkbox]").check
    click_on "Enviar"
    assert_selector "turbo-frame#announcement_request [role=status]", text: "La junta s'ho mirarà"
    assert_current_path "/comunitat"

    page.current_window.resize_to 1400, 900
    sign_in members(:anna)
    visit gestio_conversations_path
    click_on "Núria Inventada"
    click_on "Llegeix l'anunci i decideix si s'aprova"
    assert_selector "#approval-state li", text: "Falta el text en japonès."
    assert_selector "#approval-state dd", text: "https://example.com/fira"
    within_language("Japonès") { click_on "Tradueix el text en Català amb l'assistent" }
    assert_text "L'assistent està fent la traducció"
    perform_enqueued_jobs(only: ProposalJob)
    within_language("Japonès") do
      click_on "Obre-la"
      assert_field "Títol", with: "[Japanese] Fira del llibre"
      fill_in "Títol", with: "ブックフェア"
    end
    click_on "Aprova'l"
    assert_text "Aprovat. A la pàgina es veurà d'aquí a uns segons."

    visit "/ja/comunitat"
    assert_selector "main li h2", text: "ブックフェア"
    assert_selector "main li a", text: "https://example.com/fira"
  end

  test "what is missing goes away as the member writes it" do
    announcement = with_both(ends_on: nil)
    sign_in members(:anna)
    visit gestio_announcement_text_path(announcement, "ca")
    assert_selector "#approval-state li", text: "Falta l'últim dia."
    fill_in "Últim dia", with: 1.month.from_now.to_date
    within("#settings") { click_on "Desa" }
    assert_text "Quan l'aprovis, es publicaran els dos textos"
    assert_selector "#approval-state li", count: 0
    click_on "Aprova'l"
    assert_text "Aprovat. A la pàgina es veurà d'aquí a uns segons."
  end

  test "a link that another member changed is not approved until this one has read it" do
    announcement = with_both
    sign_in members(:anna)
    visit gestio_announcement_text_path(announcement, "ca")
    Announcement.find(announcement.id).update! link: "https://example.org"
    within_language("Japonès") { fill_in "Títol", with: "本の市" }
    assert_selector "#approval-state dd", text: "https://example.org"
    click_on "Aprova'l"
    assert_text "ha canviat mentre el miraves"
    assert_not_predicate announcement.reload, :approved?

    click_on "Aprova'l"
    assert_text "Aprovat. A la pàgina es veurà d'aquí a uns segons."
  end

  test "settings that nobody saved are not approved without a word" do
    announcement = with_both
    sign_in members(:anna)
    visit gestio_announcement_text_path(announcement, "ca")
    fill_in "Enllaç (no cal)", with: "https://example.org"
    dismiss_confirm { click_on "Aprova'l" }
    assert_selector "#approval h2", text: "Per aprovar"
    assert_not_predicate announcement.reload, :approved?
  end

  test "an approved one is added to an issue of the newsletter" do
    sign_in members(:anna)
    visit gestio_newsletter_issue_text_path(newsletter_issues(:autumn), "ca")
    within_language("Català") do
      click_on "Afegeix un anunci d'un altre grup"
      within("section[data-kind=announcement_card]") { find("select").find("option", text: "Concert de Nadal").select_option }
      click_on "Mira com queda"
    end
    within_frame(find("iframe")) do
      assert_selector "h3 a[href='https://example.com/concert']", text: "Concert de Nadal"
      assert_text "Cor Inventat · Fins al 5 de desembre de 2126"
    end
  end
end
