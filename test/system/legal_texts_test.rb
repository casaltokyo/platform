require "application_system_test_case"

class LegalTextPagesTest < ApplicationSystemTestCase
  setup { LegalText.write_missing }

  test "the editor keeps the tables of a text and says what is missing" do
    text = LegalText.legal_notice.sole
    before = text.newest_edition("ja").blocks.sole.words
    sign_in members(:anna)
    visit gestio_legal_text_text_path(text, "ja")
    within "#text-ja" do
      assert_selector ".lexxy-editor__content table tr", count: 16, wait: 6
      fill_in "Títol", with: "特定商取引法"
      click_on "Publica"
    end
    assert_text "No s'ha publicat", wait: 6

    saved = text.reload.newest_edition("ja")
    assert_equal "特定商取引法", saved.title
    assert_predicate saved, :draft?
    assert_equal words(before), words(saved.blocks.sole.words)
    visit legal_text_preview_path(legal_text_id: text, locale: "ja")
    assert_selector "article table tr", count: 16
  end

  test "a visitor says no to photos inside the page about them" do
    text = LegalText.photos.sole
    edition = text.newest_edition("ca")
    text.save_draft("ca", seen: edition.mark, by: nil, title: edition.title, blocks: [{kind: "text", body: "<p>Fem fotos.</p>"}]).publish(by: nil)

    visit text.path
    within "turbo-frame#photo_refusal" do
      fill_in "Nom i cognoms", with: "Núria Prova"
      fill_in "Correu electrònic", with: "nuria@example.com"
      click_on "Envia"
      assert_text "Ho tenim apuntat"
    end
    assert_current_path text.path
    assert_equal "nuria@example.com", PhotoRefusal.photo_page.sole.email_address
  end

  private

  def words(html) = Nokogiri::HTML5.fragment(html).text.gsub(/\s+/, "")
end
