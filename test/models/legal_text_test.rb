require "test_helper"

class LegalTextTest < ActiveSupport::TestCase
  setup { empty }

  test "every start of the server writes the texts that are missing, as drafts in both languages" do
    LegalText.write_missing

    assert_equal LegalText.purposes.keys.sort, LegalText.pluck(:purpose).sort
    assert_equal 16, Edition.where(owner_type: "LegalText").draft.count
    assert_equal 16, Edition.where(owner_type: "LegalText").count
    paths = LegalText.all.to_h { [it.purpose, it.path] }.compact
    assert_equal({"privacy" => "/privacitat", "legal_notice" => "/avis-legal", "refunds" => "/devolucions", "photos" => "/fotos-de-les-activitats"}, paths)
    LegalText.find_each { |text| assert_equal [nil, "ja"], %w[ja ca].map { text.newest_edition(it).source&.language } }
  end

  test "it leaves alone what is there" do
    LegalText.write_missing
    text = LegalText.privacy.sole
    text.save_draft "ca", seen: text.newest_edition("ca").mark, by: members(:anna), title: "Privacitat", blocks: []

    assert_no_difference([-> { LegalText.count }, -> { Edition.count }]) { LegalText.write_missing }
    assert_equal "Privacitat", LegalText.privacy.sole.newest_edition("ca").title
  end

  test "a page of the board that has the address already does not stop the server" do
    pages(:about).move_to "/privacitat"
    LegalText.write_missing

    assert_equal "/privacitat-2", LegalText.privacy.sole.path
  end

  test "preparing the database writes them" do
    require "rake"
    Rails.application.load_tasks unless Rake::Task.task_defined?("db:prepare")
    Rake::Task["db:prepare"].actions.last.call

    assert_equal 8, LegalText.count
  end

  test "the names in the footer lead to them" do
    links = FirstContent.texts["legal"].to_h { [it["link"], it["ca"]] }
    LegalText.write_missing

    assert_equal links, LegalText.all.select(&:has_page?).to_h { [it.path, it.name] }
  end

  test "the tables, the lists and the links of the texts reach the page" do
    LegalText.write_missing

    %w[ja ca].each do |language|
      notice, policy = %w[legal_notice privacy].map { |purpose| Nokogiri::HTML5.fragment(LegalText.of(purpose).newest_edition(language).blocks.sole.html) }
      assert_equal 16, notice.css("table tr").size
      assert_operator notice.css("td br").size, :>=, 5
      assert_equal [2, 8], [policy.css("table").size, policy.css("table").first.css("a[href^='https://']").size + 1]
      assert_equal 12, policy.css("h2").size
      assert_operator policy.css("li li").size, :>=, 7
    end
  end

  test "a text with a gap cannot be published, and says what is missing" do
    LegalText.write_missing
    edition = LegalText.privacy.sole.newest_edition("ja")

    assert_not edition.publish(by: members(:anna))
    assert_equal ["adreça registrada", "representant legal", "països on Stripe desa les dades", "països on Square desa les dades", "països on Discord desa les dades", "mesures de l'empresa del servidor", "data d'aprovació"], edition.owner.gaps(edition)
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
    text = LegalText.create!(purpose: "newsletter")
    edition = text.save_draft("ca", seen: nil, by: nil, title: "[títol]", blocks: [{kind: "text", body: "<p>［tele<strong>fon</strong>］</p>"}, {kind: "band", title: "[franja]"},
      {kind: "button", label: "[botó]", link: "/blog"}, {kind: "text", body: "<p>[amagat]</p>", hidden: true}])

    assert_equal %w[títol telefon franja botó], text.gaps(edition)
  end

  test "what the program writes in a mail is not a gap" do
    LegalText.write_missing
    text = LegalText.places_full.sole

    assert_equal ["adreça registrada", "telèfon"], text.gaps(text.newest_edition("ca"))
    assert_equal ["adreça registrada", "telèfon"], text.gaps(text.newest_edition("ja"))
    assert_empty LegalText.data_abroad.sole.then { it.gaps(it.newest_edition("ja")) }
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

  def empty
    LegalText.connection.disable_referential_integrity do
      owned = Edition.where(owner_type: "LegalText")
      Block.where(edition: owned).delete_all
      owned.delete_all
      Address.where(owner_type: "LegalText").delete_all
      LegalText.delete_all
    end
  end
end
