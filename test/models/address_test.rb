require "test_helper"

class AddressTest < ActiveSupport::TestCase
  setup { @page = pages(:about) }

  test "a page that moves twice keeps one redirect from each address it had" do
    assert @page.move_to("/nosaltres")
    assert @page.move_to("/el-casal/qui-som")

    assert_equal "/el-casal/qui-som", Page.find(@page.id).path
    assert_equal({"/qui-som" => "former", "/nosaltres" => "former", "/el-casal/qui-som" => "current"}, @page.addresses.pluck(:path, :kind).to_h)
    %w[/qui-som /nosaltres].each { assert_equal "/el-casal/qui-som", Address.leading_from(it).destination }
  end

  test "a page goes back to an address it had" do
    @page.move_to "/nosaltres"
    assert @page.move_to("/qui-som")

    assert_equal({"/qui-som" => "current", "/nosaltres" => "former"}, @page.addresses.pluck(:path, :kind).to_h)
  end

  test "an address that nobody saw is not kept" do
    page = Page.create!
    page.move_to "/esborrany"
    page.move_to "/definitiva"

    assert_equal %w[/definitiva], page.addresses.pluck(:path)
  end

  test "an address that was given up is taken only on purpose" do
    @page.move_to "/nosaltres"
    other = Page.create!

    assert_not other.move_to("/qui-som")
    assert_equal ["/qui-som ara porta a «Qui som?»."], other.errors[:path]
    assert other.move_to("/qui-som", take: true)
    assert_equal other, Address.leading_from("/qui-som").owner
    assert_equal %w[/nosaltres], @page.addresses.reload.pluck(:path)
  end

  test "the address of another page cannot be taken, not even on purpose" do
    page = Page.create!

    assert_not page.move_to("/qui-som", take: true)
    assert_equal ["/qui-som ja és l'adreça de «Qui som?». Tria'n una altra."], page.errors[:path]
    assert_not page.add_short_address("/qui-som")
    assert_equal @page, Address.leading_from("/qui-som").owner
  end

  test "a refusal leaves everything as it was" do
    @page.move_to "/nosaltres"
    post = posts(:calcotada)

    assert_not post.move_to("/qui-som", take: true)
    assert_equal @page, Address.leading_from("/qui-som").owner
    assert_equal "/blog/calcotada", post.reload.path
  end

  test "an address that the application uses is refused, also while its part is off" do
    parts(:public_site).update! switched_on_at: nil
    %w[/gestio /gestio/res /entra /ja/entra /compte /activitats /activitats/nadal /blog /blog/nadal /blog/pagina/1 /blog/pagina/2 /blog/a/b /ja /up /ca/x /assets/x].each do |path|
      assert_not @page.move_to(path), path
      assert_equal 1, @page.errors[:path].size, path
      assert_not @page.add_short_address(path), path
      @page.errors.clear
    end
    assert @page.move_to("/entrades")
  end

  test "a post lives under its folder, and a page does not" do
    post = posts(:calcotada)

    assert_not post.move_to("/calcotada-2026")
    assert_not post.move_to("/blog/a/b")
    assert_not post.move_to("/blog")
    assert_not post.move_to("/ja/blog/calcotada-2026")
    assert post.move_to("/blog/calcotada-2026")
  end

  test "an address is written with letters without accents, figures and hyphens" do
    ["/qui som", "/calçots", "/a_b", "/a--b", "/a.html", "/-a"].each do |path|
      assert_not @page.move_to(path), path
      assert_equal ["Fes servir només lletres sense accents, xifres i guions, com ara «calcotada-2027»."], @page.errors[:path]
      @page.errors.clear
    end
    assert @page.move_to("Nosaltres/")
    assert_equal "/nosaltres", @page.path
  end

  test "a page that moved in another tab moves again from where it is" do
    stale = Page.find(@page.id)
    stale.path
    MenuEntry.create! area: "footer", link: "/nosaltres", name_ca: "Nosaltres", name_ja: "Nosaltres"
    @page.move_to "/nosaltres"
    assert stale.move_to("/el-casal")

    assert_empty MenuEntry.where(link: %w[/qui-som /nosaltres])
    assert_equal "/el-casal", Page.find(@page.id).path
  end

  test "an entry of the menu that waited for an address leads to the page that takes it as a short one" do
    entry = menu_entries(:contacte)
    assert_not entry.leads_somewhere?
    assert @page.add_short_address("/contacte")

    assert_equal @page.path, entry.reload.link
    assert entry.leads_somewhere?
  end

  test "the home page stays at the start" do
    assert_not pages(:home).move_to("/inici")
    assert_equal ["La pàgina d'inici no pot canviar d'adreça."], pages(:home).errors[:path]
  end

  test "an address of the old site can have accents, percent signs and Japanese, or be only in Japanese" do
    {"/calçotada" => "/cal%C3%A7otada", "/single-post/2019/春の会" => "/single-post/2019/%E6%98%A5%E3%81%AE%E4%BC%9A", "/100%" => "/100%25",
     "/ja/single-post/x-1" => "/ja/single-post/x-1"}.each do |path, asked|
      Address.create!(path:, kind: "wix", owner: @page)
      assert_equal @page, Address.leading_from(asked)&.owner, asked
    end
    # The same letter in two pieces.
    assert_equal @page, Address.leading_from("/calc%CC%A7otada").owner
    assert_nil Address.leading_from("/single-post/x-1")
  end

  test "an old address can lead to a list, and needs one of the two" do
    address = Address.create!(path: "/news", kind: "wix", place: "/blog")

    assert_equal "/blog", address.destination
    assert_not Address.new(path: "/x", kind: "wix").valid?
    assert_not Address.new(path: "/y", kind: "wix", place: "/blog", owner: @page).valid?
    assert_not Address.new(path: "/y", kind: "wix", place: "/\\example.com").valid?
  end

  test "an address is suggested from the title, with a number when it is taken" do
    assert_equal "/qui-som-2", @page.suggested_path
    assert_equal "/blog/noticia", Post.new.suggested_path
    {"Activitats" => "/activitats-2", "Blog" => "/blog-2", "Entra" => "/entra-2", "el_casal" => "/el-casal", "日本" => "/pagina"}.each do |title, path|
      assert_equal path, Page.create!.tap { it.save_draft("ca", seen: nil, by: nil, title:, blocks: []) }.suggested_path
    end
  end

  test "a post cannot take a place of the application as a short address" do
    %w[/ja/exemple /activitats /assets/x /cdn-cgi/x /blog/altra /blog/a/b].each { assert_not posts(:calcotada).add_short_address(it), it }
    assert posts(:calcotada).add_short_address("/calcots")
  end
end
