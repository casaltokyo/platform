require "application_system_test_case"
require "support/sample_corrections"

class CorrectionListTest < ApplicationSystemTestCase
  include SampleCorrections

  test "a member refuses one, changes another and approves the rest without leaving the page" do
    bring posts: %w[a b c].map { old_post(it, "Festa #{it}", paragraph("Un dinà")) }
    %w[a b c].each { found of(it), finding("dinà", "dinar") }
    sign_in members(:anna)
    visit gestio_root_path
    open_from_menu "La web", "Correccions"

    within("article", text: "Festa a") { click_on "Rebutja-la" }
    assert_selector "article", text: /Festa a.*Rebutjada/m
    within("article", text: "Festa b") do
      click_on "Canvia-la"
      fill_in "Paraules noves", with: "àpat"
      click_on "Desa el canvi"
      assert_selector "ins", text: "àpat"
    end
    # Somebody who is still writing has not decided.
    within("article", text: "Festa c") do
      click_on "Canvia-la"
      fill_in "Paraules noves", with: "a mig escriure"
    end
    accept_confirm { click_on "Aprova-ho i publica-ho tot" }

    assert_text "S'ha publicat 1 text."
    assert_selector "#to-approve article", count: 1, text: "Festa c"
    assert_equal ["<p>Un dinà</p>", "<p>Un àpat</p>", "<p>Un dinà</p>"], %w[a b c].map { body live(it) }
  end

  test "the Japanese shows only when somebody opens it" do
    bring posts: [old_post("a", "例の祭り", paragraph("会場は例町です。"), language: "ja")]
    found of("a"), finding("例町", "見本町", language: "ja", kind: "place", old_meaning: "Example Town", new_meaning: "Sample Town"), english_title: "Sample party"
    sign_in members(:anna)
    visit gestio_corrections_path

    assert_selector "article h3", text: "Sample party"
    assert_no_text "例町"
    find("summary", text: "Mostra l'original").click
    assert_text "例町 → 見本町"
  end
end
