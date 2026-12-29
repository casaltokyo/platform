require "application_system_test_case"
require "support/journey"
require "support/subscribing"

# From somebody who asks for the newsletter to the issue in their mail.
class NewsletterJourneyTest < ApplicationSystemTestCase
  include Journey
  include Subscribing

  test "somebody asks for the newsletter, and gets the issue that a member wrote and approved in two languages" do
    send_the_welcome
    somebody_subscribes
    the_assistant_writes_japanese
    a_member_writes_the_issue
    a_member_sends_it
    it_arrives
  end

  private

  # It has to go first, and here it went before.
  def send_the_welcome = NewsletterIssue.write_welcome && NewsletterIssue.welcome.update_all(sent_at: Time.current)

  def somebody_subscribes
    on_a_phone
    visit root_path
    perform_enqueued_jobs do
      within "section[aria-labelledby=newsletter-title]" do
        fill_in "Correu electrònic", with: "lectora@example.com"
        click_on "Enviar"
      end
      assert_selector "h1", text: "Mira el correu"
    end
    visit last_link
    click_on "Vull rebre el butlletí"
    assert_text "Rebràs el butlletí general"
  end

  # What the stand-in answers has brackets, and an issue with something in brackets cannot be approved.
  def the_assistant_writes_japanese
    Fake::OpenRouterGateway.answers["translation"] = ->(fields) { {texts: fields["texts"].map { |text| {name: text["name"], text: text["text"].sub(/(?<=\A|>)(?=[^<])/, "日本語 ")} }} }
  end

  def a_member_writes_the_issue
    page.current_window.resize_to 1400, 900
    as members(:anna)
    visit gestio_newsletter_issues_path
    fill_in "Assumpte d'un butlletí nou", with: "Butlletí de gener"
    click_on "Crea el butlletí"
    assert_field "Assumpte del correu", with: "Butlletí de gener"
    @issue = NewsletterIssue.where(purpose: nil).order(:created_at).last
    within_language("Català") do
      first("section[data-kind=activity_card]").fill_in "Unes frases (no cal)", with: "Vine a menjar castanyes!"
      # The others have no page in Japanese.
      all("section[data-kind]").drop(2).each { it.click_on "Esborra" }
      click_on "Aprova"
      assert_text "Aprovat"
    end

    within_language("Japonès") { find("#ask-translation-ja").click }
    assert_text "L'assistent està fent la traducció"
    let_the_platform_work
    within_language("Japonès") do
      click_on "Obre-la"
      assert_field "Assumpte del correu", with: "日本語 Butlletí de gener"
      click_on "Aprova"
      assert_text "Aprovat"
    end
  end

  def a_member_sends_it
    visit gestio_newsletter_issue_text_path(@issue, "ca")
    perform_enqueued_jobs { click_on("Envia-me'n una prova") && assert_text("La prova va cap a anna@example.com") }
    mail_to "anna@example.com", about: "Butlletí de gener"
    accept_confirm { find(:button, text: /\AEnvia'l a \d+ person/).click }
    assert_text "S'està enviant"
    let_the_platform_work
  end

  def it_arrives
    mail = mail_to("lectora@example.com", about: "Butlletí de gener")
    assert_match "Vine a menjar castanyes!", words_of(mail)
    assert_match(/@casal\.tokyo\z/, mail.from.sole)
    as_a_visitor
    visit link_in(mail, containing: "/butlleti")
    assert_text "Butlletí"
  end
end
