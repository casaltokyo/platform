require "test_helper"

class LegalTextTest < ActiveSupport::TestCase
  setup { empty }

  test "every start of the server writes the texts that are missing, as drafts in both languages" do
    LegalText.write_missing

    assert_equal LegalText.purposes.keys.sort, LegalText.pluck(:purpose).sort
    assert_equal 26, Edition.where(owner_type: "LegalText").draft.count
    assert_equal 26, Edition.where(owner_type: "LegalText").count
    paths = LegalText.all.to_h { [it.purpose, it.path] }.compact
    assert_equal({"privacy" => "/privacitat", "legal_notice" => "/avis-legal", "refunds" => "/devolucions", "photos" => "/fotos-de-les-activitats"}, paths)
    LegalText.find_each { |text| assert_equal [nil, "ja"], %w[ja ca].map { text.newest_edition(it).source&.language } }
    assert_equal %w[ja], LegalText.all.map(&:language_written).uniq
  end

  test "it leaves alone what is there" do
    LegalText.write_missing
    text = LegalText.privacy.sole
    text.save_draft "ca", seen: text.newest_edition("ca").mark, by: members(:anna), title: "Privacitat", blocks: []

    assert_no_difference([-> { LegalText.count }, -> { Edition.count }]) { LegalText.write_missing }
    assert_equal "Privacitat", LegalText.privacy.sole.newest_edition("ca").title
  end

  test "a draft that nobody has touched says what a new file says, and what the board saved or published stays" do
    LegalText.write_missing
    of_before, saved, published = %w[privacy photos refunds].map { LegalText.of it }
    [of_before, saved, published].each { |text| %w[ja ca].each { rewrite text, it, by: nil } }
    rewrite saved, "ca", by: members(:anna)
    published.newest_edition("ja").update_columns state: "archived", published_at: Time.current

    LegalText.follow_files
    assert_equal [["プライバシーポリシー", "Política de privacitat"], %w[Abans Abans]], [of_before, saved].map { titles_of it }
    assert_equal "Abans", LegalText.of("refunds").newest_edition("ca").title
    assert_not LegalText.of("privacy").newest_edition("ca").outdated?
    assert_no_changes(-> { Edition.order(:id).pluck(:version, :updated_at) }) { LegalText.follow_files }
  end

  test "a page of the board that has the address already does not stop the server" do
    pages(:about).move_to "/privacitat"
    LegalText.write_missing

    assert_equal "/privacitat-2", LegalText.privacy.sole.path
    LegalText::ABOUT_PRIVACY.product(%w[ja ca]) do |purpose, language|
      html = LegalText.of(purpose).newest_edition(language).blocks.sole.html
      assert_equal ["/privacitat-2"], Nokogiri::HTML5.fragment(html).css("a").map { it["href"] }
    end
  end

  test "preparing the database writes them" do
    require "rake"
    Rails.application.load_tasks unless Rake::Task.task_defined?("db:prepare")
    2.times do
      Rake::Task["db:prepare"].actions.last.call
      assert_equal 13, LegalText.count
      assert_equal "Política de privacitat", LegalText.of("privacy").newest_edition("ca").title
      rewrite LegalText.of("privacy"), "ca", by: nil
    end
  end

  test "the tables, the lists and the links of the files reach the page" do
    LegalText.write_missing

    LegalText::PAGES.keys.product(%w[ja ca]) do |purpose, language|
      file = Nokogiri::HTML5.fragment(LegalText::FOLDER.join("#{purpose}.#{language}.html").read)
      page = Nokogiri::HTML5.fragment(LegalText.of(purpose).newest_edition(language).blocks.sole.html)
      ["table tr", "td br", "table a[href]", "h2", "li li", "strong"].each { |part| assert_equal file.css(part).size, page.css(part).size, "#{part} in #{purpose}.#{language}" }
    end
    assert_operator Nokogiri::HTML5.fragment(LegalText.privacy.sole.newest_edition("ja").blocks.sole.html).css("table a[href]").size, :>, 0
  end

  test "a text with a gap cannot be published, and says what is missing" do
    LegalText.write_missing
    edition = LegalText.privacy.sole.newest_edition("ja")

    assert_not edition.publish(by: members(:anna))
    assert_equal ["adreça registrada", "representant legal", "data d'aprovació"], edition.owner.gaps(edition)
    assert_predicate edition.reload, :draft?
  end

  test "it is published once nothing is in brackets" do
    LegalText.write_missing
    text = LegalText.refunds.sole
    body = text.newest_edition("ca").blocks.sole.body.body.to_html

    assert_equal ["data d'aprovació"], text.gaps(text.newest_edition("ca"))
    edition = text.save_draft("ca", seen: text.newest_edition("ca").mark, by: nil, title: "Devolucions", blocks: [{kind: "text", body: body.sub("[data d'aprovació]", "1 de gener del 2027")}])
    assert edition.publish(by: members(:anna))
  end

  test "a gap is seen in the title, in brackets of a Japanese keyboard and in any block that visitors see" do
    text = LegalText.create!(purpose: "refunds")
    edition = text.save_draft("ca", seen: nil, by: nil, title: "[títol]", blocks: [{kind: "text", body: "<p>［tele<strong>fon</strong>］</p>"}, {kind: "band", title: "[franja]"},
      {kind: "button", label: "[botó]", link: "/blog"}, {kind: "text", body: "<p>[amagat]</p>", hidden: true}])

    assert_equal %w[títol telefon franja botó], text.gaps(edition)
  end

  test "a sentence holds only text, because a form shows it beside a box" do
    sentence = LegalText.create!(purpose: "newsletter")

    assert_raises(ArgumentError) { sentence.save_draft("ca", seen: nil, by: nil, title: "Butlletí", blocks: [{kind: "button", label: "Blog", link: "/blog"}]) }
  end

  test "a sentence that would show nothing cannot be published" do
    sentence = LegalText.create!(purpose: "newsletter")

    [[], [{kind: "text", body: "<p> </p>"}], [{kind: "text", body: "<p>Accepto.</p>", hidden: true}]].each do |blocks|
      edition = sentence.save_draft("ca", seen: sentence.newest_edition("ca")&.mark, by: nil, title: "Butlletí", blocks:)
      assert_not edition.publish(by: members(:anna))
      assert edition.errors.of_kind?(:base, :no_text)
    end
  end

  test "what the program writes in a mail is not a gap" do
    LegalText.write_missing
    text = LegalText.places_full.sole

    assert_equal ["adreça registrada", "telèfon"], text.gaps(text.newest_edition("ca"))
    assert_equal ["adreça registrada", "telèfon"], text.gaps(text.newest_edition("ja"))
    assert_empty LegalText.data_abroad.sole.then { it.gaps(it.newest_edition("ja")) }
  end

  test "a gap in a section that waits for a part counts, and one in a hidden block does not" do
    LegalText.write_missing
    text = LegalText.privacy.sole
    list = {kind: "list", source: "activities", count: "4"}
    band = {kind: "band", title: "[títol]", columns: [[{kind: "text", body: "<p>[telèfon]</p>"}, {kind: "text", body: "<p>[amagat]</p>", hidden: true}, list]]}
    Part[:activities].switch_off
    edition = text.save_draft("ca", seen: text.newest_edition("ca").mark, by: members(:anna), title: "Privacitat", blocks: [{kind: "text", body: "<p>Text</p>"}, band])

    assert_equal %w[títol telèfon], text.gaps(edition)
    assert_not edition.publish(by: members(:anna))
  end

  test "nobody hides, moves or deletes one" do
    LegalText.write_missing
    text = LegalText.privacy.sole

    assert_not text.update(hidden_at: Time.current)
    assert_not text.reload.move_to("/dades")
    assert_not text.destroy
    assert_equal "/privacitat", text.reload.path
  end

  private

  def rewrite(text, language, by:) = text.save_draft(language, seen: text.newest_edition(language).mark, by:, title: "Abans", blocks: [{kind: "text", body: "<p>Abans</p>"}])

  def titles_of(text) = LegalText.find(text.id).then { |now| %w[ja ca].map { now.newest_edition(it).title } }

  def empty
    RegisteredAddress.delete_all
    LegalText.connection.disable_referential_integrity do
      owned = Edition.where(owner_type: "LegalText")
      Block.where(edition: owned).delete_all
      owned.delete_all
      Address.where(owner_type: "LegalText").delete_all
      LegalText.delete_all
    end
  end
end
