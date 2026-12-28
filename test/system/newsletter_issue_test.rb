require "application_system_test_case"

class NewsletterIssueSystemTest < ApplicationSystemTestCase
  setup do
    # A change is saved after two seconds.
    Capybara.default_max_wait_time = 6
    sign_in members(:anna)
  end

  teardown { Capybara.default_max_wait_time = 2 }

  test "a member writes an issue, sees the mail, and approves it once nothing is missing" do
    visit gestio_newsletter_issues_path
    fill_in "Assumpte d'un butlletí nou", with: "Butlletí de Nadal"
    click_on "Crea el butlletí"

    within_language("Català") do
      assert_selector "section[data-kind=activity_card]", count: 2
      first("section[data-kind=activity_card]").fill_in "Unes frases (no cal)", with: "Vine a menjar castanyes!"
      click_on "Aprova"
      assert_text "No s'ha aprovat: hi falta alguna cosa."
      assert_text "«Escriu aquí les novetats, o esborra aquest bloc»"

      all("section[data-kind=text]").last(2).each { it.click_on "Esborra" }
      click_on "Mira com queda"
    end
    within_frame(find("iframe")) do
      assert_text "Vine a menjar castanyes!"
      assert_selector "h3 a", text: "Sopar de germanor"
    end

    click_on "Torna al text"
    within_language("Català") { click_on "Aprova" }
    assert_text "Aprovat. S'envia a part, des de dalt de la pàgina."
  end

  test "an activity is added to an issue, and one that is not chosen stops the approval" do
    visit gestio_newsletter_issue_text_path(newsletter_issues(:autumn), "ca")
    within_language("Català") do
      click_on "Afegeix una activitat"
      assert_selector "section[data-kind=activity_card]", count: 2
      click_on "Aprova"
      assert_text "Falta triar una activitat, o la que hi havia s'ha esborrat."

      within(all("section[data-kind=activity_card]").last) { find("select").find("option", text: "Sopar de germanor").select_option }
      click_on "Aprova"
    end
    assert_text "Aprovat. S'envia a part, des de dalt de la pàgina."
  end

  test "a member sends an issue once the question is answered" do
    contacts(:merce).subscriptions.create! subject: "activities", source: "site"
    visit gestio_newsletter_issue_text_path(newsletter_issues(:autumn), "ca")
    dismiss_confirm("Vols enviar «Butlletí de tardor» a 1 persona?") { click_on "Envia'l a 1 persona" }
    assert_empty NewsletterIssue::Delivery.all

    accept_confirm { click_on "Envia'l a 1 persona" }
    assert_text "S'està enviant a 1 persona."
    assert_text "Falta 1 persona."
  end
end
