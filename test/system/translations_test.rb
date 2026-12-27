require "application_system_test_case"

class TranslationsTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  setup do
    @post = posts(:calcotada)
    Capybara.default_max_wait_time = 6
    page.current_window.resize_to 1400, 900
    sign_in members(:anna)
  end

  teardown do
    Capybara.default_max_wait_time = 2
    page.current_window.resize_to 1280, 900
  end

  test "a member asks for a translation of what is on the screen, reads it, publishes it, and finds it on the site" do
    open_editor
    within_language("Català") { fill_in "Títol", with: "Calçotada nova" }
    ask
    assert_text "L'assistent està fent la traducció"
    until_the_page_has_looked
    work

    within_language("Japonès") do
      assert_text "La traducció de l'assistent ja és a l'esborrany"
      click_on "Obre-la"
      assert_field "Títol", with: "[Japanese] Calçotada nova"
      assert_selector ".lexxy-editor__content[contenteditable=true]", text: "[Japanese] Porta un davantal."
      click_on "Publica"
    end
    assert_text "Publicat. A la web es veurà d'aquí a uns segons."

    visit "/ja#{@post.path}"
    assert_selector "h1", text: "[Japanese] Calçotada nova"
  end

  test "what somebody has just written is replaced only after a yes" do
    open_editor
    within_language("Japonès") { fill_in "Títol", with: "下書き" }
    dismiss_confirm { ask }
    assert_field "Títol", with: "下書き"
    assert_empty Proposal.all

    accept_confirm { ask }
    assert_text "L'assistent està fent la traducció"
    work
    within_language("Japonès") { click_on "Obre-la" }
    assert_field "Títol", with: "[Japanese] Calçotada"
  end

  test "what is written while the assistant works is not lost" do
    open_editor
    ask
    assert_text "L'assistent està fent la traducció"
    within_language("Japonès") do
      fill_in "Títol", with: "人が書いた"
      assert_text "Esborrany desat"
    end
    work
    within_language("Japonès") do
      assert_text "algú ha canviat aquest text mentre es feia"
      assert_field "Títol", with: "人が書いた"
      accept_confirm { click_on "Posa-hi la traducció" }
      assert_field "Títol", with: "[Japanese] Calçotada"
    end
  end

  test "a translation that nobody wants is discarded, and what was written stays" do
    open_editor
    ask
    assert_text "L'assistent està fent la traducció"
    within_language("Japonès") do
      fill_in "Títol", with: "人が書いた"
      assert_text "Esborrany desat"
    end
    work
    click_on "Descarta la traducció"

    assert_no_button "Descarta la traducció"
    within_language("Japonès") { assert_field "Títol", with: "人が書いた" }
    assert_predicate Proposal.sole, :discarded?
  end

  private

  def open_editor
    visit gestio_post_text_path(@post, "ja")
    assert_selector "section[aria-label='Japonès'] [contenteditable=true]"
    assert_selector "section[aria-label='Català'] [contenteditable=true]"
  end

  def within_language(name, &) = within("section[aria-label='#{name}']", &)
  def ask = within_language("Japonès") { click_on "Tradueix el text en Català amb l'assistent" }

  # Once in vain, so that what arrives later is seen by a second look.
  def until_the_page_has_looked
    looked = "performance.getEntriesByType('resource').some(it => it.name.endsWith('/traduccio') && it.responseEnd > 0)"
    50.times { evaluate_script(looked) ? (return assert(true)) : sleep(0.2) }
    flunk "The page never asked for the translation"
  end

  def work = perform_enqueued_jobs(only: ProposalJob)
end
