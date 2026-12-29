require "test_helper"

class MenuEntryTest < ActiveSupport::TestCase
  test "an entry leads somewhere only while its page can be seen" do
    entry = MenuEntry.create!(area: "menu", name_ca: "Taller", name_ja: "教室", link: "/taller")
    assert_not entry.leads_somewhere?

    page = Page.create!
    page.move_to "/taller"
    assert_not entry.reload.leads_somewhere?
    page.save_draft("ca", seen: nil, by: nil, title: "Taller", blocks: []).publish(by: nil)
    assert entry.reload.leads_somewhere?

    page.reload.update! hidden_at: Time.current
    assert_not entry.reload.leads_somewhere?
    page.update! hidden_at: nil
    assert entry.reload.leads_somewhere?
    page.reload.live_edition("ca").withdraw
    assert_not entry.reload.leads_somewhere?
  end

  test "a network is known by its address" do
    {"https://www.instagram.com/casal" => "instagram", "https://x.com/casal" => "x", "http://twitter.com/casal" => "x", "https://facebook.com" => "facebook", "https://example.com/x.com/" => nil, "/x.com" => nil, nil => nil}.each do |link, network|
      assert_equal [network], [MenuEntry.new(link:).network], link
    end
  end

  test "each network has its sign" do
    assert_equal MenuEntry::NETWORKS.values.uniq.sort, Rails.root.glob("app/assets/images/social-*.svg").map { it.basename(".svg").to_s.delete_prefix("social-") }.sort
  end

  test "an entry of an activity leads nowhere while their part is off, and one of a page does" do
    entry = MenuEntry.create!(area: "menu", name_ca: "x", name_ja: "x", link: activities(:chestnuts).path)
    assert entry.leads_somewhere?

    parts(:activities).switch_off
    assert_not entry.leads_somewhere?
    assert menu_entries(:footer_qui_som).leads_somewhere?
  end

  test "an entry follows its page to another address" do
    pages(:about).move_to "/nosaltres"

    assert_equal "/nosaltres", menu_entries(:footer_qui_som).reload.link
    assert menu_entries(:footer_qui_som).leads_somewhere?
  end

  test "an entry follows its page however its address was typed, also a short or former one" do
    pages(:about).add_short_address "/junta"
    pages(:about).move_to "/nosaltres"
    entry = menu_entries(:footer_qui_som)

    ["/Nosaltres/", "/junta", "/qui-som", "/ja/nosaltres"].each do |link|
      entry.update! link: "/un-altre"
      entry.update!(link:)
      assert_equal "/nosaltres", entry.link
      assert entry.leads_somewhere?
    end
  end

  test "a link to a page of the application is kept as it opens" do
    entry = menu_entries(:footer_qui_som)
    entry.update! link: "/Blog/"
    assert_equal "/blog", entry.link
  end

  test "the link to a post with a date appears by itself" do
    freeze_time
    entry = MenuEntry.create!(area: "menu", name_ca: "x", name_ja: "x", link: "/blog/encara-no")

    assert_not entry.leads_somewhere?
    assert EdgePurge.exists?(tag: EdgeTags::SITE, due_at: posts(:later).published_at)
    travel_to posts(:later).published_at
    assert entry.leads_somewhere?
  end

  test "a list of the application and another site are always there, and an address of nothing is not" do
    {"/blog" => true, "https://example.com" => true, "mailto:hola@example.com" => true, "/res" => false, nil => false}.each do |link, there|
      assert_equal there, MenuEntry.new(link:).leads_somewhere?, link.inspect
    end
  end

  test "while the public site is off no page is there" do
    parts(:public_site).update! switched_on_at: nil

    assert_not menu_entries(:inici).leads_somewhere?
    assert_not MenuEntry.new(link: "/blog").leads_somewhere?
  end

  test "an entry moves one place among those next to it, and purges every page" do
    names = -> { MenuEntry.menu.at_the_top.in_order.pluck(:name_ca) }
    first, second, *rest = names.call
    EdgePurge.delete_all

    menu_entries(:inici).move "up"
    assert_equal [first, second, *rest], names.call
    menu_entries(:inici).move "down"
    assert_equal [second, first, *rest], names.call
    assert_equal [EdgeTags::SITE], EdgePurge.distinct.pluck(:tag)
  end

  test "there is one level below, and only in the menu" do
    below = menu_entries(:patufets_programacio)

    assert MenuEntry.new(area: "menu", name_ca: "x", name_ja: "x", parent: menu_entries(:inici)).valid?
    assert_not MenuEntry.new(area: "menu", name_ca: "x", name_ja: "x", parent: below).valid?
    assert_not MenuEntry.new(area: "footer", name_ca: "x", name_ja: "x", parent: menu_entries(:footer_qui_som)).valid?
  end

  test "an entry of the menu is not below one of the footer" do
    assert_not MenuEntry.new(area: "menu", parent: menu_entries(:footer_qui_som), name_ca: "x", name_ja: "x").valid?
  end

  test "a link that runs, or that has no beginning, is refused" do
    ["javascript:alert(1)", "example.com", "/a b", "/qui-som?x=1"].each { |link| assert_not MenuEntry.new(area: "menu", name_ca: "x", name_ja: "x", link:).valid?, link }
    assert_equal "/blog", MenuEntry.new(link: "/ja/blog").link
  end

  test "a page in the menu, and the home page, cannot be deleted" do
    assert_not pages(:about).destroy
    assert_equal ["No es pot esborrar: el menú o el peu hi porten. Treu-la primer del menú."], pages(:about).errors[:base]
    assert_not pages(:home).destroy

    menu_entries(:footer_qui_som).destroy!
    assert pages(:about).reload.destroy
  end
end
