require "test_helper"

class MenuHelperTest < ActionView::TestCase
  include LanguageHelper

  test "an entry has an address only when its page exists" do
    assert_dom_equal "<a>Contacte</a>", menu_link(SiteMenu::Entry.new(name: :contact, path: "/nowhere"))

    page = SiteMenu::Entry.new(name: :contact, path: "/gestio")
    assert_dom_equal '<a href="/gestio">Contacte</a>', menu_link(page)
    assert_dom_equal '<a href="/ja/gestio">連絡先</a>', I18n.with_locale(:ja) { menu_link page }
  end

  test "the open page is marked in either language, and so is the entry that holds it" do
    patufets = SiteMenu::MAIN.find { it.name == :patufets }

    ["/patufets/arxiu", "/ja/patufets/arxiu"].each do |path|
      request.path = path
      assert open_page?(patufets), path
      assert_equal %i[patufets_archive], patufets.entries.select { open_page? it }.map(&:name)
      assert_not open_page?(SiteMenu::MAIN.first)
    end

    request.path = "/ja/gestio"
    page = SiteMenu::Entry.new(name: :contact, path: "/gestio")
    assert_dom_equal '<a href="/gestio" aria-current="page">Contacte</a>', menu_link(page)
  end

  test "the same page in the other language" do
    {"/" => "/ja", "/ja" => "/", "/blog/nadal" => "/ja/blog/nadal", "/ja/blog/nadal" => "/blog/nadal", "/jardins" => "/ja/jardins"}.each do |path, other|
      request.path = path
      assert_equal other, this_page_in(path.match?(%r{\A/ja(/|\z)}) ? :ca : :ja)
      assert_equal path, this_page_in(path.match?(%r{\A/ja(/|\z)}) ? :ja : :ca)
    end

    request.path = "/ja.html"
    assert_equal %w[/ /ja], %i[ca ja].map { this_page_in it }
  end
end
