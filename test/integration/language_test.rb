require "test_helper"

class LanguageTest < ActionDispatch::IntegrationTest
  JAPANESE = {"Accept-Language" => "ja,en;q=0.5"}

  test "a browser set to Japanese gets Catalan at the Catalan address" do
    get "/", headers: JAPANESE

    assert_response :success
    assert_select "html[lang=ca]"
    assert_select "h1", /La comunitat catalana/
  end

  test "only the path gives the language, not a parameter" do
    get "/?locale=ja"
    assert_select "html[lang=ca]"

    get "/ja", headers: {"Accept-Language" => "ca"}
    assert_select "html[lang=ja]"
  end

  test "every page of visitors speaks the language of its address" do
    LegalText.write_missing
    sign_in members(:anna)
    addresses = SiteAddresses.list.reject { it.controller.start_with? "gestio/" }.map(&:path).select { it.match? %r{\A/(ja|entra|butlleti|classes-de-catala|compte|blog|el-meu-paquet|la-meva-inscripcio|no-vull-sortir-a-les-fotos)?(/|\z)} }
    assert_operator addresses.size, :>=, 8

    pages = addresses.select do |path|
      get path
      next unless response.successful? && response.media_type == "text/html"

      assert_select "html[lang=#{path.start_with?("/ja") ? "ja" : "ca"}]", {count: 1}, path
    end
    assert_equal %w[/ /blog /butlleti /butlleti/baixa /butlleti/confirmacio /butlleti/correu /butlleti/temes /classes-de-catala/peticio /classes-de-catala/peticio/formulari /compte /compte/claus/nova /compte/familia /compte/familia/baixa /compte/familia/criatures/nova /el-meu-paquet /entra /entra/enllac /la-meva-inscripcio /no-vull-sortir-a-les-fotos /no-vull-sortir-a-les-fotos/formulari], pages.reject { it.start_with? "/ja" }.sort
    assert_equal %w[/ja /ja/activitats /ja/blog /ja/butlleti /ja/butlleti/baixa /ja/butlleti/confirmacio /ja/butlleti/correu /ja/butlleti/temes /ja/calendari /ja/classes-de-catala/peticio /ja/classes-de-catala/peticio/formulari /ja/compte /ja/compte/claus/nova /ja/compte/familia /ja/compte/familia/baixa /ja/compte/familia/criatures/nova /ja/comunitat /ja/comunitat/peticio /ja/comunitat/peticio/rebuda /ja/contacte/missatge /ja/contacte/missatge/rebut /ja/donatius/import /ja/el-meu-paquet /ja/entra /ja/entra/enllac /ja/fotos /ja/la-meva-inscripcio /ja/no-vull-sortir-a-les-fotos /ja/no-vull-sortir-a-les-fotos/formulari /ja/patufets/correus /ja/patufets/programacio], pages.select { it.start_with? "/ja" }.sort
  end

  test "a page for signing in names itself and the Casal once in its title" do
    get sign_in_path

    assert_select "title", text: "Entra · Casal Català Tokyo", count: 1
  end

  test "the page of a link keeps its secret in the other language" do
    get "/entra/enllac?secret=a%26b&other=1"

    assert_select "header a[hreflang=ja][href='/ja/entra/enllac?secret=a%26b&other=1']"
  end

  test "a language the site does not speak is not found" do
    get "/en"
    assert_response :not_found
  end
end
