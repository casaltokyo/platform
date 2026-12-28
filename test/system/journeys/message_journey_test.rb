require "application_system_test_case"
require "support/journey"

# A message from the site to its answer, with a reminder because nobody answers for days.
class MessageJourneyTest < ApplicationSystemTestCase
  include Journey

  setup do
    Conversation.destroy_all
    FirstContent.create
    DutyTurn.where(starts_on: DutyTurn.beginning_on(Date.current)).delete_all
    DutyTurn.create! starts_on: DutyTurn.beginning_on(Date.current), member: members(:bernat)
    Fake::OpenRouterGateway.answers["message_reading"] = {topic: "activities", needs_answer: true, urgent: false, summary: "Vol venir amb la seva germana.", draft: "Bon dia! [resposta]", draft_in_catalan: nil}
  end

  test "a message goes to who is on duty, waits too long, and is answered with the draft of the assistant" do
    on_a_phone
    visit "/contacte"
    page.scroll_to find("turbo-frame#contact_message")
    {"Nom" => "Núria", "Cognom(s)" => "Inventada", "e-mail" => "nuria@example.com", "Missatge" => "Bon dia! Puc venir amb la meva germana?"}.each { |field, with| fill_in field, with: }
    find("turbo-frame#contact_message input[type=checkbox]").check
    click_on "Enviar"
    assert_text "Et respondrem al correu"
    let_the_platform_work
    assert_equal [members(:bernat), "waiting"], Conversation.sole.then { [it.responsible, it.state] }

    # Five days later, with a weekend and a holiday in between.
    travel_to Time.zone.local(2027, 1, 18, 9)
    perform_enqueued_jobs { LateConversationsJob.perform_later }
    assert_equal Conversation.sole, BoardNotice.where(kind: "late_message").sole.subject

    as members(:bernat)
    visit gestio_conversations_path
    click_on "Núria Inventada"
    assert_text "Vol venir amb la seva germana."
    assert_field "Respon", with: "Bon dia! [resposta]"
    fill_in "Respon", with: "Bon dia! I tant, us esperem."
    click_on "Envia la resposta"
    assert_text "Resposta enviada."
    let_the_platform_work
    assert_match "I tant, us esperem.", words_of(mail_to("nuria@example.com"))
    assert_equal "answered", Conversation.sole.state
  end
end
