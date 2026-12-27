require "test_helper"
require "support/query_count"

class PublicPagesTest < ActionDispatch::IntegrationTest
  include QueryCount

  FALLBACK = "main p[role=note]"

  test "a page and a post open at their addresses, in each language" do
    {"/qui-som" => "Qui som?", "/blog/calcotada" => "Calçotada", "/ja/blog/calcotada" => "カルソッツパーティー"}.each do |path, title|
      get path
      assert_response :success
      assert_select "h1", title
      assert_select FALLBACK, count: 0
      assert_select "meta[name=robots]", count: 0
    end
    assert_select "main", /エプロンをお持ちください。/
    assert_select "main article[lang=ja]"
  end

  test "a text that is missing in one language shows the other at the same address, says so and is not listed" do
    {"/ja/blog/taller-de-cuina" => ["Taller de cuina", "ca", "このページの日本語版はまだありません。カタルーニャ語で表示しています。"],
     "/blog/cinema" => ["映画の夕べ", "ja", "Aquest text encara no existeix en català. El pots llegir en japonès."]}.each do |path, (title, language, line)|
      get path
      assert_response :success
      assert_select "main article[lang=#{language}] h1", title
      assert_select FALLBACK, line
      assert_select "head meta[name=robots][content=noindex]"
    end
  end

  test "the switch leads to the same page in the other language" do
    get "/ja/blog/taller-de-cuina"
    assert_select "header a[hreflang=ca][href='/blog/taller-de-cuina']"
  end

  test "each list has the posts of its language, newest first, without those of the future" do
    get "/blog"
    assert_equal ["Calçotada", "Taller de cuina", "Trobada 11"], titles.first(3)
    assert_not_includes titles, "Encara no"

    get "/ja/blog"
    assert_equal ["カルソッツパーティー", "映画の夕べ", "集まり 11"], titles.first(3)
  end

  test "a list has 12 posts a page, and a page that does not exist is not found" do
    get "/blog"
    assert_equal 12, titles.size
    assert_select "main nav a[aria-current=page]", "1"
    assert_select "main nav a[href='/blog/pagina/2']"
    first = titles

    get "/blog/pagina/2"
    assert_equal ["Trobada 1", "Trobada 0"], titles
    assert_empty first & titles
    assert_select "main nav a[href='/blog']"

    get "/blog?page=2"
    assert_select "main nav [aria-current=page]", "1"
    %w[/blog/pagina/3 /blog/pagina/1 /blog/pagina/0 /blog/pagina/x].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "an empty list says so" do
    Post.update_all hidden_at: Time.current
    get "/ja/blog"

    assert_response :success
    assert_select "main p", "日本語のお知らせはまだありません。"
  end

  test "a list asks the database the same number of times for one post and for twelve" do
    get "/blog"
    twelve = queries { get "/blog" }
    assert_equal 12, titles.size
    Post.where.not(id: posts(:calcotada).id).update_all hidden_at: Time.current
    one = queries { get "/blog" }

    assert_equal 1, titles.size
    assert_equal one, twelve
  end

  test "a post with a date is not found until then, also for a member, and appears by itself" do
    freeze_time
    sign_in members(:anna)
    get "/blog/encara-no"
    assert_response :not_found
    get "/blog"
    tags = response.headers["cache-tag"].split(",")

    posts(:later).update! published_at: 1.day.from_now
    travel 1.day
    get "/blog/encara-no"
    assert_response :success
    get "/blog"
    assert_equal "Encara no", titles.first
    assert_includes tags, "t-#{EdgePurge.where(due_at: Time.current).pluck(:tag).grep(/list/).sole}"
  end

  test "a page or a post that is hidden, withdrawn or never published is not found" do
    pages(:about).update! hidden_at: Time.current
    posts(:only_catalan).live_edition("ca").withdraw
    Page.create!.move_to "/nova"

    %w[/qui-som /blog/taller-de-cuina /nova /res /ja/res].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "an old address leads in one step to the page, in the language that was asked" do
    pages(:about).move_to "/nosaltres"
    pages(:about).move_to "/el-casal"
    Address.create! path: "/ja/single-post/2019/春", kind: "wix", owner: posts(:calcotada)
    Address.create! path: "/news", kind: "wix", place: "/blog"

    {"/qui-som" => "/el-casal", "/nosaltres" => "/el-casal", "/ja/qui-som" => "/ja/el-casal", "/calcotada2026" => "/blog/calcotada", "/ja/calcotada2026" => "/ja/blog/calcotada",
     "/ja/single-post/2019/%E6%98%A5" => "/ja/blog/calcotada", "/news" => "/blog", "/El-Casal" => "/el-casal", "/BLOG/calcotada" => "/blog/calcotada"}.each do |old, new|
      get old
      assert_response :moved_permanently, old
      assert_equal new, URI(response.location).path, old
      assert_equal "no-store", response.headers["cache-control"], old
      get response.location
      assert_response :success, new
    end
  end

  test "an old address of something that is hidden is not found" do
    posts(:calcotada).update! hidden_at: Time.current
    get "/calcotada2026"

    assert_response :not_found
  end

  test "an address that is not text is refused" do
    ["/%FF", "/blog/%C0%AF"].each do |path|
      get path
      assert_response :bad_request
    end
  end

  test "a stored text that would run something shows only its words" do
    draft = pages(:about).save_draft("ca", seen: pages(:about).newest_edition("ca").mark, by: nil, title: "<script>alert(1)</script>",
      blocks: [{kind: "text", body: '<p onclick="a()">Hola<script>alert(2)</script></p><a href="javascript:alert(3)">x</a><img src=x onerror=alert(4)>'}])
    draft.publish(by: nil)
    get "/qui-som"

    assert_select "main article p", "Hola"
    assert_select "main article a", "x"
    assert_select "main article script, main article img, main article [onclick], main article [href]", count: 0
    assert_select "h1", "<script>alert(1)</script>"
    assert_no_match(/<script>alert|javascript:/, response.body)
  end

  test "a block that is hidden or empty leaves nothing" do
    home = pages(:home)
    home.save_draft("ca", seen: home.newest_edition("ca").mark, by: nil, title: "Un\nDos", blocks: [
      {kind: "text", body: "<p>Es veu</p>"}, {kind: "text", body: "<p>Amagat</p>", hidden: true}, {kind: "text", body: "<p><br></p>"}, {kind: "text", body: "<hr>"}
    ]).publish(by: nil)
    get "/"

    assert_select "main .rich-text", count: 2
    assert_select "main", {text: /Amagat/, count: 0}
    assert_select "h1 span", "Dos"
  end

  test "the title of a page has its signs once" do
    pages(:about).tap { it.save_draft("ca", seen: it.newest_edition("ca").mark, by: nil, title: "L'arxiu & més", blocks: []).publish(by: nil) }
    get "/qui-som"

    assert_select "title", "L'arxiu & més · Casal Català Tokyo"
  end

  test "with the public site off nothing is found" do
    parts(:public_site).update! switched_on_at: nil
    %w[/ /qui-som /blog /blog/calcotada /calcotada2026].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  private

  def titles = css_select("main ul li a span.font-bold").map(&:text)
end
