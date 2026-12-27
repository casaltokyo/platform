require "test_helper"

class MenuHelperTest < ActionView::TestCase
  include LanguageHelper

  test "an entry has an address only when its page can be seen" do
    assert_dom_equal "<a>Contacte</a>", menu_link(menu_entries(:contacte))

    assert_dom_equal '<a href="/qui-som">Qui som?</a>', menu_link(menu_entries(:footer_qui_som))
    assert_dom_equal '<a href="/ja/qui-som">私たちについて</a>', I18n.with_locale(:ja) { menu_link menu_entries(:footer_qui_som) }
    assert_dom_equal '<a href="https://x.com/casaltokyo">X</a>', I18n.with_locale(:ja) { menu_link menu_entries(:social_x) }
  end

  test "the open page is marked in either language, and so is the entry that holds it" do
    ["/patufets/arxiu", "/ja/patufets/arxiu"].each do |path|
      request.path = path
      assert_equal %w[Patufets], menu(:menu).select { open_below? it }.map(&:name_ca), path
      assert_equal ["Arxiu Patufets"], menu_entries(:patufets).entries.select { open_page_at? it.link }.map(&:name_ca)
    end

    request.path = "/ja/qui-som"
    assert_dom_equal '<a href="/qui-som" aria-current="page">Qui som?</a>', menu_link(menu_entries(:footer_qui_som))
  end

  test "an entry with a page of its own and others below shows its page first" do
    menu_entries(:patufets).update! link: "/qui-som"
    request.path = "/qui-som"

    assert_equal ["Patufets", *menu_entries(:patufets).shown_entries.map(&:name_ca)], menu(:menu).find { it.name_ca == "Patufets" }.list.map(&:name_ca)
    assert_equal %w[Patufets], menu(:menu).select { open_below? it }.map(&:name_ca)
  end

  test "the same page in the other language" do
    {"/" => "/ja", "/ja" => "/", "/blog/nadal" => "/ja/blog/nadal", "/ja/blog/nadal" => "/blog/nadal", "/jardins" => "/ja/jardins"}.each do |path, other|
      request.path = path
      assert_equal other, this_page_in(path.match?(%r{\A/ja(/|\z)}) ? :ca : :ja)
      assert_equal path, this_page_in(path.match?(%r{\A/ja(/|\z)}) ? :ja : :ca)
    end
  end
end
