require "application_system_test_case"
require "support/sample_conversations"

class InboxTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper
  include SampleConversations

  setup do
    Conversation.destroy_all
    page.current_window.resize_to 390, 844
  end

  teardown { page.current_window.resize_to 1280, 900 }

  test "a visitor writes from the page of the site, stays in it, and a member answers from a phone" do
    FirstContent.create
    visit "/contacte"
    page.scroll_to find("turbo-frame#contact_message")
    fill_in "Nom", with: "Núria"
    fill_in "Cognom(s)", with: "Inventada"
    fill_in "e-mail", with: "nuria@example.com"
    fill_in "Missatge", with: "Bon dia! Puc venir amb la meva germana?"
    find("input[type=checkbox]").check
    click_on "Enviar"
    assert_selector "turbo-frame#contact_message [role=status]", text: "Et respondrem al correu"
    assert_selector "h1", text: "Contacta amb el Casal"
    assert_current_path "/contacte"
    perform_enqueued_jobs

    sign_in members(:anna)
    visit gestio_conversations_path
    assert_selector "#unassigned li", text: "Núria Inventada"
    click_on "Núria Inventada"
    click_on "Ho porto jo"
    assert_text "Ara ho portes tu."
    assert_no_horizontal_scroll
    fill_in "Respon", with: "I tant! Us esperem."
    click_on "Envia la resposta"
    assert_text "Resposta enviada."
    assert_selector "#messages li", text: "I tant! Us esperem."

    perform_enqueued_jobs
    assert_equal ["nuria@example.com"], ActionMailer::Base.deliveries.last.to
  end

  test "a draft of the assistant is completed and sent from a phone" do
    Fake::OpenRouterGateway.answers["message_reading"] = {topic: "classes", needs_answer: true, urgent: true, summary: "Vol saber quan comencen les classes.",
      draft: "こんにちは。[data]", draft_in_catalan: "Bon dia. [data]"}
    sign_in members(:anna)
    asked = conversation("授業はいつ始まりますか。")
    visit gestio_conversation_path(asked)
    assert_text "L'assistent està llegint el missatge."
    fill_in "Respon", with: "Hola"
    perform_enqueued_jobs
    # The page asks every three seconds.
    assert_text "Vol saber quan comencen les classes.", wait: 10
    assert_field "Respon", with: "Hola"

    visit gestio_conversations_path
    assert_selector "#unassigned li", text: "Urgent"
    assert_no_horizontal_scroll
    click_on asked.name
    assert_field "Respon", with: "こんにちは。[data]"
    find("summary", text: "Llegeix-lo en català").click
    assert_text "Bon dia. [data]"
    assert_no_horizontal_scroll
    fill_in "Respon", with: "こんにちは。9月です。"
    click_on "Envia la resposta"
    assert_text "Resposta enviada."
    assert_equal "accepted", Proposal.sole.decision
  end

  private

  def assert_no_horizontal_scroll
    assert page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth")
  end
end
