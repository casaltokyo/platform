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

  test "a page shows every kind of block, those inside others too" do
    get "/qui-som"

    assert_select "article figure img[alt='Un turó verd'][srcset*='hill-medium.webp 800w']"
    assert_equal %w[sun-full.webp hill-full.webp], css_select("article ul a[href*='-full.webp']").map { it["href"][/[^\/]+\z/] }
    assert_select "article video[src$='film.mp4'][preload=metadata][controls]"
    assert_select "article p:has(a[href$='programme.pdf'])", /programa\.pdf\s+\(PDF, 117 KB\)/
    assert_select "article a[href='/contacte']", "Escriu-nos"
    posts, activities = ["Calçotada", "Taller de cuina", "Trobada 11", "Trobada 10", "Trobada 9", "Trobada 8"], ["Castanyada", "El cos i els castells", "Sopar de germanor"]
    assert_equal [posts.first(4), activities, (activities + posts).first(8)], css_select("article ul:has(li a span.font-bold)").map { |list| list.css("a span.font-bold:first-child").map(&:text) }
    assert_select ".band-burgundy" do
      assert_select "h2", "Voluntaris"
      assert_select "img[src*='sun'][alt='']"
      assert_select "a[href='/blog']", /Sant Jordi/
      assert_select "a[href='https://example.com']", "M'interessa"
    end
  end

  test "a page loads nothing from the site of a video until it is asked for" do
    get "/qui-som"

    assert_select "template iframe[src='https://www.youtube-nocookie.com/embed/abcdefghijk?autoplay=1']"
    outside = Nokogiri::HTML5(response.body).tap { it.css("template").remove }.css("[src], link[href]").map { it["src"] || it["href"] }
    assert_not_empty outside
    assert_empty outside.grep(/youtube|vimeo|ytimg/)
  end

  test "a link inside a block stays in the language of the page" do
    get "/ja/qui-som"
    assert_select ".band a[href='/ja/blog']"
  end

  test "a picture has the size that was chosen, and is a tile only when it is wide and has a link and a caption" do
    show({kind: "picture", photo_id: photos(:sun).id}, {kind: "picture", photo_id: photos(:sun).id, size: "small", caption: "El sol"},
      {kind: "picture", photo_id: photos(:sun).id, link: "https://example.com"}, {kind: "picture", photo_id: photos(:sun).id, link: "/blog", caption: "Notícies"},
      {kind: "picture", photo_id: photos(:sun).id, size: "small", link: "/activitats", caption: "Activitats"},
      {kind: "picture", photo_id: photos(:sun).id, size: "medium", link: "/donatius", caption: "Donatius"}, {kind: "picture", photo_id: photos(:hill).id, link: "/contacte"})

    assert_select "main article figure", 5
    assert_select "main article figure.max-w-185", 3
    assert_select "main article figure.max-w-92\\.5", 1
    assert_select "main article figure.max-w-46\\.25 figcaption", "El sol"
    # The photo has no description, and the link needs a name.
    assert_select "main article figure a[href='https://example.com'][aria-label='https://example.com'] img:not(.object-cover)", 1
    assert_select "main article figure.max-w-92\\.5 a[href='/donatius'][aria-label='Donatius']", 1
    assert_select "main article figure a[href='/contacte']:not([aria-label]) img[alt='Un turó verd']", 1
    assert_select "main article a[href='/blog'] img.object-cover + span.bg-red", "Notícies"
    assert_select "main article a[href='/activitats'] img.w-20 + span:not(.bg-red)", "Activitats"
  end

  test "a photo asks for a file as wide as the place that it has" do
    picture = {kind: "picture", photo_id: photos(:sun).id}
    small, medium, tile = picture.merge(size: "small"), picture.merge(size: "medium"), picture.merge(link: "/blog", caption: "Notícies")
    show(picture, small, medium, tile, {kind: "columns", count: "4", columns: [[picture], [{kind: "text", body: "<p>El sol</p>"}]]}, {kind: "columns", count: "3", columns: [[picture], [picture], [picture]]}, {kind: "columns", count: "3", columns: [[picture], [picture], [picture, picture]]})

    widths = css_select("main article img").map { |image| image["sizes"].split(", ").reject { it.include?("resolution") }.map { it.split.last } }
    assert_equal [%w[740px 100vw 90vw], %w[185px], %w[370px 370px 90vw], %w[980px 100vw 90vw], %w[245px 50vw 90vw],
      *%w[50vw 50vw 90vw 50vw 50vw 50vw 50vw].map { ["326px", "50vw", it] }], widths
  end

  test "small pictures stand beside each other on a phone, and larger ones two in a row" do
    picture = {kind: "picture", photo_id: photos(:sun).id, link: "/blog", caption: "Notícies"}
    show({kind: "columns", count: "2", columns: [[picture.merge(size: "small")], [picture.merge(size: "small")]]}, {kind: "columns", count: "2", columns: [[picture], [picture]]})

    assert_select "main article div.flex.flex-wrap img.w-20", 2
    assert_select "main article div.grid.grid-cols-2 img.object-cover", 2
  end

  test "a section has the bar and the photo as they were chosen, and its first buttons beside the title" do
    button, text = {kind: "button", label: "Vine", link: "/blog"}, {kind: "text", body: "<p>Hola</p>"}
    show({kind: "band", title: "Un", colour: "navy", photo_id: photos(:sun).id, columns: [[button, text]]}, {kind: "band", title: "Dos", bar: "red", photo_id: photos(:sun).id, photo_strength: "clear"},
      {kind: "band", title: "Tres", colour: "yellow"}, {kind: "band", title: "Quatre", colour: "black", bar: "none"})

    assert_equal %w[bg-yellow bg-red bg-black hidden], css_select("main article h2").map { it["class"][/before:(\S+)/, 1] }
    assert_equal [nil, "band-picture-clear"], css_select("main article .band-picture").map { it["class"][/band-picture-\w+/] }
    assert_select "main article h2 + div a", "Vine"
    assert_select "main article .band.text-center h2", "Quatre"
  end

  test "the home page ends with the form for writing to the Casal, once the text about data is published" do
    get "/"
    assert_select "main turbo-frame#contact_message[src='/contacte/missatge']"
    get "/ja"
    assert_select "main turbo-frame#contact_message[src='/ja/contacte/missatge']"

    editions(:data_abroad_ca, :data_abroad_ja).each(&:withdraw)
    get "/"
    assert_select "main h1"
    assert_select "turbo-frame#contact_message", count: 0
  end

  test "the end of every page is in both languages, with the signs of the networks" do
    %w[/ /ja].each do |path|
      get path
      assert_equal [["ca", "Qui som?"], ["ja", "私たちについて"]], css_select("footer ul:first-child a span").map { [it["lang"], it.text] }
      assert_equal %w[Instagram X Facebook], css_select("footer a img[src*='social-']").pluck("alt")
    end
  end

  test "a button has the colour that was chosen" do
    show(*Block::Button::COLOURS.map { {kind: "button", label: it, link: "/blog", colour: it} })

    assert_equal [%w[red bg-red!], %w[yellow bg-yellow!]], css_select("main article a.button").filter_map { |link| link["class"][/bg-\w+!/]&.then { [link.text, it] } }.sort
  end

  test "a button is on the left, or in the middle when that was chosen" do
    show({kind: "button", label: "Un", link: "/blog"}, {kind: "button", label: "Dos", link: "/blog", place: "center"})

    assert_select "main article a.button", 2
    assert_equal %w[Dos], css_select("main article .text-center > a.button").map(&:text)
  end

  test "a gallery is squares, or whole pictures when that was chosen" do
    ids = [photos(:sun).id, photos(:hill).id]
    show({kind: "gallery", photo_ids: ids})
    assert_select "main article ul img.aspect-square", 2
    show({kind: "gallery", photo_ids: ids, layout: "whole"})
    assert_select "main article ul img", 2
    assert_select "main article ul img.aspect-square", 0
  end

  test "a photo of a gallery keeps its Catalan description on a Japanese page" do
    photos(:sun).update_columns description_ca: "El sol", description_ja: nil
    photos(:hill).update_columns description_ca: nil, description_ja: nil
    pages(:about).save_draft("ja", seen: nil, by: nil, title: "私たち", blocks: [{kind: "gallery", photo_ids: [photos(:sun).id, photos(:hill).id]}]).publish(by: nil)
    get "/ja/qui-som"

    assert_equal [nil, "写真を開く"], css_select("article li > a").pluck("aria-label")
    assert_select "article li img[alt='El sol'][lang=ca]"
  end

  test "what is hidden, empty or not ready is left out" do
    blocks(:about_columns).update_columns hidden: true
    blocks(:about_band).update_columns settings: {colour: "navy"}
    photos(:hill).web_versions.delete_all
    photos(:hill).update_columns state: "pending"
    blocks(:about_file).update_columns settings: {}
    get "/qui-som"

    assert_response :success
    assert_select "article video"
    assert_select "article .band", count: 0
    assert_select "article img[src*=hill]", count: 0
    assert_select "article a[href$='programme.pdf']", count: 0
  end

  test "a page is purged when a photo, a file or a post of its lists changes" do
    get "/qui-som"
    tags = response.headers["cache-tag"].split(",")
    [-> { photos(:hill).web_versions.first.update! width: 1 }, -> { site_files(:programme).destroy! }, -> { posts(:only_catalan).update! author: "Bernat Prova" }].each do |change|
      EdgePurge.delete_all
      change.call
      assert tags.intersect?(EdgePurge.pluck(:tag).map { "t-#{it}" })
    end
  end

  test "a page asks the database the same number of times for one block of a kind and for ten" do
    get "/qui-som"
    one = queries { get "/qui-som" }
    10.times do |number|
      %i[about_picture about_gallery about_file about_film].each { |name| Block.insert! blocks(name).attributes.merge("id" => Block.new_id, "position" => 20 + number) }
    end
    many = queries { get "/qui-som" }

    assert_select "article figure img[src*=hill]", 11
    assert_equal one, many
  end

  test "a post shows its poster in the lists, and the logo without one" do
    get "/blog"

    assert_select "main li a[href='/blog/calcotada'] img[src*=poster][alt='Un cartell groc']"
    assert_select "main li a[href='/blog/taller-de-cuina'] img[src*=logo]"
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
    assert_equal %w[/blog/pagina/2 /ja/blog], css_select("header a[hreflang]").pluck("href").uniq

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
    travel_to Time.current.beginning_of_minute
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

  def show(*blocks)
    page = Page.find(pages(:about).id)
    assert page.save_draft("ca", seen: page.newest_edition("ca").mark, by: nil, title: "Qui som?", blocks:).publish(by: nil)
    get "/qui-som"
    assert_response :success
  end

  def titles = css_select("main ul li a span.font-bold").map(&:text)
end
