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
    shot "contact_form"
    click_on "Enviar"
    assert_selector "turbo-frame#contact_message [role=status]", text: "Et respondrem al correu"
    assert_selector "h1", text: "Contacta amb el Casal"
    assert_current_path "/contacte"
    perform_enqueued_jobs

    sign_in members(:anna)
    visit gestio_conversations_path
    assert_selector "#unassigned li", text: "Núria Inventada"
    shot "inbox"
    click_on "Núria Inventada"
    click_on "Ho porto jo"
    assert_text "Ara ho portes tu."
    assert_no_horizontal_scroll
    shot "conversation"
    fill_in "Respon", with: "I tant! Us esperem."
    click_on "Envia la resposta"
    assert_text "Resposta enviada."
    assert_selector "#messages li", text: "I tant! Us esperem."

    perform_enqueued_jobs
    assert_equal ["nuria@example.com"], ActionMailer::Base.deliveries.last.to
  end

  private

  def assert_no_horizontal_scroll
    assert page.evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth")
  end

  def shot(name)
    save_screenshot "#{ENV["SHOTS"]}/#{name}_390.png" if ENV["SHOTS"]
  end
end
