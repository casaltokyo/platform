require "test_helper"

class RegisteredAddressTest < ActiveSupport::TestCase
  setup do
    RegisteredAddress.delete_all
    LegalText.write_missing
    # The fixtures have it published, and only a draft takes the address.
    LegalText.of("places_full").then do |text|
      text.editions.each { it.blocks.delete_all }
      text.editions.delete_all
      text.reload.write_first_draft
    end
    @address = RegisteredAddress.new(in_japanese: "東京都見本区例町3", in_latin_letters: "3 Reimachi")
  end

  test "it fills the gap in the drafts of the legal texts, each in its writing, and corrects itself there" do
    waiting = with_gap
    assert_operator waiting.size, :>=, 4
    save in_japanese: "東京都見本区例町4", in_latin_letters: "4 Reimachi & Co"

    assert_empty with_gap
    waiting.each do |text, language|
      words = LegalText.find(text.id).newest_edition(language).words
      assert_includes words, (language == "ja") ? "東京都見本区例町4" : "4 Reimachi & Co"
    end

    save in_latin_letters: "5 Reimachi & Co"
    assert_includes words("legal_notice", "ca"), "5 Reimachi & Co"
    assert_not_includes words("legal_notice", "ca"), "4 Reimachi"
    assert_includes words("legal_notice", "ja"), "東京都見本区例町4"
  end

  test "a draft that nobody has touched has the address and still follows its file, and what a member saved is theirs" do
    touched = LegalText.of("places_full")
    touched.save_draft "ca", seen: touched.newest_edition("ca").mark, by: members(:anna), title: "Llista", blocks: [{kind: "text", body: "<p>[adreça registrada]</p>"}]
    save in_latin_letters: "4 Reimachi & Co"
    LegalText.of("legal_notice").then { it.save_draft "ca", seen: it.newest_edition("ca").mark, by: it.newest_edition("ca").saved_by, title: "Abans", blocks: [] }

    LegalText.follow_files
    assert_match(/\AAvís legal .*4 Reimachi & Co/, words("legal_notice", "ca"))
    assert_equal "Llista 4 Reimachi & Co", words("places_full", "ca")
    assert_no_changes(-> { LegalText.all.flat_map { |text| text.newest_editions.map(&:version) } }) { LegalText.follow_files }
  end

  test "a translation that was up to date stays so, and one that was behind stays behind" do
    behind, up_to_date = LegalText.of("places_full"), LegalText.of("legal_notice")
    behind.newest_edition("ca").update_columns source_version: 0
    save in_japanese: "東京都見本区例町4"

    assert_equal [true, false], [behind, up_to_date].map { LegalText.find(it.id).newest_edition("ca").outdated? }
  end

  test "a translation whose source is gone gets the address too" do
    text = LegalText.of("legal_notice")
    text.newest_edition("ja").destroy!
    save in_latin_letters: "4 San'ei \"B\" <b>1</b>"
    assert_includes words("legal_notice", "ca"), "4 San'ei \"B\" <b>1</b>"

    save in_latin_letters: "5 San'ei"
    assert_includes words("legal_notice", "ca"), "5 San'ei"
    assert_not_includes words("legal_notice", "ca"), "4 San"
  end

  test "what is published stays as people read it" do
    edition = LegalText.of("legal_notice").newest_edition("ja")
    edition.update_columns state: "live", published_at: Time.current
    assert_no_changes(-> { edition.reload.words }) { save in_japanese: "東京都見本区例町4" }
  end

  test "a gap is no address" do
    assert_not @address.update(in_japanese: "[adreça registrada]")
    assert_not @address.update(in_japanese: " ")
  end

  private

  def save(**) = @address.update!(**)
  def words(purpose, language) = LegalText.of(purpose).newest_edition(language).words
  def with_gap = LegalText.all.flat_map { |text| text.newest_editions.select { it.in_brackets.include? "adreça registrada" }.map { [text, it.language] } }
end
