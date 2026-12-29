require "test_helper"
require "support/patufets"

class ProgrammeTest < ActionDispatch::IntegrationTest
  include Patufets

  setup { two_weeks_before_the_session }

  test "each session has its own letter, day, hours, place, price and way in, in each language" do
    {"" => ["Tardor 2126", "El cos i els castells", "Hola, famílies! Farem una torre.", ["Dia diumenge, 24 de gener", "Hora 10:00 – 12:00", "Lloc Sala del Parc", "Preu 1.500 ¥ per criatura", "Inscripció Hi vull venir!"]],
     "/ja" => ["2126年秋", "体と人間の塔", "みんなで塔を作ります。", ["日付 1月24日(日)", "時間 10:00〜12:00", "場所 公園ホール", "料金 お子さま1名につき1,500円", "お申し込み 参加する！"]]}.each do |language, (term, title, letter, rows)|
      get "#{language}/patufets/programacio"
      assert_response :success
      assert_select ".season-autumn h2", term
      assert_select "article h3", title
      assert_select "article .rich-text", letter
      assert_equal rows, css_select("article ul > li > div").map { it.text.squish }
      assert_select "article a[href='#{language}/activitats/els-castells-2126/inscripcio']"
      assert_select "article img[src]"
      assert_select ".season-calendar li", /#{title}/
    end
  end

  test "the page is stored for everybody, and says nothing of who comes" do
    session_confirmed @pau, @nil
    get "/patufets/programacio"
    assert_equal "max-age=0, public, s-maxage=86400", response.headers["cache-control"]
    assert_select "article h3", "El cos i els castells"
    assert_no_match(/Pau|Nil|Cacauets|Mercè|merce@/, response.body)
    assert_select "turbo-frame", 0
  end

  test "a session of the past, one that is called off and one without a text in that language" do
    editions(:castells_ja).update_columns state: "draft"
    get "/ja/patufets/programacio"
    assert_select "main p", "現在、公開しているプログラムはありません。"

    @session.cancel by: nil
    get "/patufets/programacio"
    assert_select "article li", /Aquesta sessió s'ha anul·lat/
    assert_select "article a[href$=inscripcio]", 0

    @session.reload.take_up_again
    @session.update! venue: nil
    get "/patufets/programacio"
    assert_select "article li", /El lloc es dirà més endavant/

    travel_to @session.ends_at
    get "/patufets/programacio"
    assert_select "article li", 4
    assert_select "article li", /Ja s'ha fet/
    assert_select "article a[href$=inscripcio]", 0
  end

  test "the way in is an address of mail while the form cannot be shown, and a full session says that there is a list" do
    legal_texts(:contact_phone).editions.update_all state: "draft"
    get "/patufets/programacio"
    assert_select "article a[href='mailto:info@casal.tokyo']"
    legal_texts(:contact_phone).editions.update_all state: "live"

    @session.update! places: 1
    session_confirmed @pau
    get "/patufets/programacio"
    assert_select "article li", /Hi vull venir!\s*Llista d'espera/
  end

  test "the page is purged when a session, its term or a new session changes" do
    get "/patufets/programacio"
    tags = response.headers["cache-tag"].split(",")
    [terms(:autumn_2126), @session, venues(:hall), rates(:castells_minor)].each { assert_includes tags, "t-#{it.edge_tags.first}", it.class.name }
    ["te-list", "ac-list"].each { assert_includes tags, "t-#{it}" }
  end
end
