require "test_helper"
require "support/sample_announcements"

class CommunityPageTest < ActionDispatch::IntegrationTest
  include SampleAnnouncements

  test "each announcement says whose it is, until when, and its whole link" do
    {"" => ["Comunitat", "Concert de Nadal", "Cor Inventat · Fins al 5 de desembre de 2126", /Cantarem cançons/], "/ja" => ["コミュニティ", "クリスマスコンサート", "Cor Inventat · 2126年12月5日(木)まで", /クリスマスの歌/]}.each do |language, (title, name, line, words)|
      get "#{language}/comunitat"
      assert_response :success
      assert_match(/s-maxage/, response.headers["cache-control"])
      assert_select "h1", title
      assert_select "main li", 1
      assert_select "main li h2", name
      assert_select "main li p", line
      assert_select "main li .rich-text", words
      assert_select "main li a[href='https://example.com/concert'][rel='nofollow noopener']", "https://example.com/concert"
      assert_select "turbo-frame#announcement_request[src='#{language}/comunitat/peticio'] a[href='#{language}/comunitat/peticio']"
    end
  end

  test "with none it says so kindly, and how to send one" do
    announcements(:concert).destroy!
    requested
    {"" => /Ara mateix no hi ha cap anunci/, "/ja" => /現在、掲載中のお知らせはありません/}.each do |language, words|
      get "#{language}/comunitat"
      assert_response :success
      assert_select "main p", words
      assert_select "main li", 0
      assert_select "turbo-frame#announcement_request"
    end
  end

  test "with ten, the one that ends first is the first, and the page asks the database no more than with two" do
    approved ends_on: 1.day.from_now
    with_two = queries { get announcements_path }
    8.times { approved title: "Fira #{it}", ends_on: (it + 2).days.from_now }

    assert_equal with_two, queries { get announcements_path }
    assert_equal ["Fira del llibre", *8.times.map { "Fira #{it}" }, "Concert de Nadal"], css_select("main li h2").map(&:text)
  end

  test "the page carries the tag of its list, also when it is empty" do
    announcements(:concert).destroy!
    get announcements_path
    assert_includes response.headers["cache-tag"].split(","), "t-an-list"
  end

  test "while the part is off its address answers not found, and nothing leads to it" do
    FirstContent.create
    MenuEntry.create! area: "menu", name_ca: "Comunitat", name_ja: "コミュニティ", link: "/comunitat"
    leading = -> { ["/", "/ja", "/contacte", "/ja/contacte", "/sitemap.xml"].select { |path| get(path) && response.body.match?(%r{(href="|http://[^/<"]+)(/ja)?/comunitat}) } }
    assert_equal ["/", "/ja", "/contacte", "/ja/contacte", "/sitemap.xml"], leading.call

    parts(:community_page).switch_off
    assert_empty leading.call
    %w[/comunitat /ja/comunitat].each do |path|
      get path
      assert_response :not_found
    end
  end

  test "the board can put the page in the menu, and no page of its own at that address" do
    sign_in members(:anna)
    get new_gestio_menu_entry_path
    assert_select "option[value='/comunitat']", "Comunitat"
    assert_not pages(:about).move_to("/comunitat")
  end

  private

  def queries(&)
    count = 0
    ActiveSupport::Notifications.subscribed(->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" }, "sql.active_record", &)
    count
  end
end
