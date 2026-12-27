require "test_helper"
require "support/query_count"

class SearchEnginesTest < ActionDispatch::IntegrationTest
  include QueryCount

  PLATFORM, SITE = "new.example.com", "www.example.com"

  setup do
    Rails.configuration.x.site_hosts = [PLATFORM, SITE]
    host! SITE
  end
  teardown { Rails.configuration.x.site_hosts = [] }

  test "nothing at the platform's own address is listed, and search engines can read that" do
    host! PLATFORM
    ["/", "/ja/blog", "/entra", "/sitemap.xml", "/robots.txt"].each do |path|
      get path
      assert_equal "noindex", response.headers["x-robots-tag"], path
    end
    assert_equal ["User-agent: *", "Disallow: /gestio"], response.body.lines(chomp: true).reject(&:empty?)

    host! SITE
    get "/"
    assert_nil response.headers["x-robots-tag"]
    get "/robots.txt"
    assert_equal "text/plain", response.media_type
    assert_includes response.body, "Sitemap: http://#{SITE}/sitemap.xml"
  end

  test "a visitor cannot have a page made for another host than the one of the address" do
    get "/", headers: {"X-Forwarded-Host" => PLATFORM}

    assert_nil response.headers["x-robots-tag"]
    assert_equal "http://#{SITE}/", css_select("link[rel=canonical]").sole["href"]
  end

  test "a page with a port in its links is not stored" do
    get "/"
    assert_match(/public/, response.headers["cache-control"])

    host! "#{SITE}:1337"
    get "/"
    assert_response :success
    assert_equal "no-store", response.headers["cache-control"]
  end

  test "a page names its own address and that of its translation" do
    ["/blog/calcotada", "/ja/blog/calcotada?utm_source=x"].each do |path|
      get path
      assert_equal "http://#{SITE}#{path.split("?").first}", css_select("link[rel=canonical]").sole["href"]
      assert_equal({"ca" => "http://#{SITE}/blog/calcotada", "ja" => "http://#{SITE}/ja/blog/calcotada"}, translations)
    end

    get "/ja/"
    assert_equal I18n.t("public.description", locale: :ja), social("description")
    assert_equal "http://#{SITE}/ja", css_select("link[rel=canonical]").sole["href"]
    assert_equal "http://#{SITE}/", translations["ca"]

    get "/blog/"
    assert_equal "http://#{SITE}/blog", css_select("link[rel=canonical]").sole["href"]
  end

  test "a text without a translation names none, and the page that shows it in its place is not listed" do
    get "/blog/taller-de-cuina"
    assert_select "link[rel=canonical]", 1
    assert_empty translations

    get "/ja/blog/taller-de-cuina"
    assert_select "meta[name=robots][content=noindex]"
    assert_select "link[rel=canonical]", 0
    assert_empty translations
  end

  test "the second page of a list has its own address and no translation" do
    get "/blog/pagina/2"
    assert_equal "http://#{SITE}/blog/pagina/2", css_select("link[rel=canonical]").sole["href"]
    assert_empty translations
  end

  test "a post shows its poster, its title and its first words in social networks" do
    get "/blog/calcotada"

    assert_equal "Calçotada", social("title")
    assert_equal "article", social("type")
    assert_match %r{\Ahttps?://.+poster-social\.jpg\z}, social("image")
    assert_select "meta[name='twitter:card'][content=summary_large_image]"
    assert_equal social("description"), css_select("meta[name=description]").sole["content"]
    assert_equal posts(:calcotada).live_edition("ca").summary, social("description")
  end

  test "a page without a poster shows its first picture, and one without pictures the sign of the Casal" do
    get "/qui-som"
    assert_match %r{hill-social\.jpg\z}, social("image")

    get "/blog/taller-de-cuina"
    assert_equal "http://#{SITE}/icon.png", social("image")
    assert_equal "Cuinem junts.", social("description")

    get "/blog"
    assert_equal I18n.t("public.description"), social("description")
  end

  test "the sitemap has what can be seen, in the languages in which it is published" do
    get "/sitemap.xml"
    assert_equal "application/xml", response.media_type
    listed = sitemap.css("url > loc").map(&:text)

    assert_empty %w[/ /ja /blog /ja/blog /qui-som /blog/calcotada /ja/blog/calcotada /blog/taller-de-cuina].map { "http://#{SITE}#{it}" } - listed
    assert_empty listed.grep(%r{/ja/qui-som|/ja/blog/taller-de-cuina|encara-no|gestio|esborrany})
    assert_equal listed.uniq, listed
    together = sitemap.css("url").find { it.at_css("loc").text.end_with? "/blog/calcotada" }
    assert_equal %w[ca ja], together.xpath("*[@rel='alternate']").pluck("hreflang")
    listed.each { |address| get address and assert_response(:success, address) }
  end

  test "the sitemap is purged by what appears, changes its address or is hidden" do
    get "/sitemap.xml"
    tags = response.headers["cache-tag"].split(",")
    [-> { posts(:calcotada).move_to "/blog/una-altra" }, -> { pages(:about).update! hidden_at: Time.current }, -> { Post.create! }].each do |change|
      EdgePurge.delete_all
      change.call
      assert_not_empty EdgePurge.pluck(:tag).map { "t-#{it}" } & tags
    end
    # The one of the future, at its moment.
    assert_includes tags, "t-po-#{posts(:later).id.last 12}"
  end

  test "the sitemap takes as many queries for many posts as for few" do
    get "/sitemap.xml"
    few = queries { get "/sitemap.xml" }
    5.times do |number|
      post = Post.create!(published_at: 1.day.ago)
      post.save_draft("ca", seen: nil, by: nil, title: "Nova #{number}", blocks: []).publish(by: nil)
      post.move_to "/blog/nova-#{number}"
    end

    assert_equal few, queries { get "/sitemap.xml" }
    assert_includes response.body, "/blog/nova-4"
  end

  private

  def social(name) = css_select("meta[property='og:#{name}']").sole["content"]
  def translations = css_select("link[rel=alternate][hreflang]").to_h { [it["hreflang"], it["href"]] }
  def sitemap = Nokogiri::XML(response.body).remove_namespaces!
end
