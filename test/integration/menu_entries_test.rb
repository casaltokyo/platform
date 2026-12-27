require "test_helper"

class MenuEntriesTest < ActionDispatch::IntegrationTest
  setup { sign_in members(:anna) }

  test "a member adds an entry, moves it and hides it" do
    post gestio_menu_entries_path, params: {menu_entry: {area: "menu", name_ca: "La junta", name_ja: "役員", link: "/qui-som", other_link: ""}}
    assert_redirected_to gestio_menu_entries_path
    entry = MenuEntry.last
    assert_equal "La junta", names.last

    patch gestio_menu_entry_position_path(entry, direction: "up")
    assert_equal "La junta", names[-2]
    assert_select "header a[href='/qui-som']", "La junta"
    get "/ja"
    assert_select "header a[href='/ja/qui-som']", "役員"

    delete gestio_menu_entry_visibility_path(entry)
    assert_not_includes names, "La junta"
    post gestio_menu_entry_visibility_path(entry)
    assert_includes names, "La junta"
  end

  test "an entry goes below another, and is renamed in both languages" do
    get new_gestio_menu_entry_path(area: "menu", parent_id: menu_entries(:patufets))
    assert_select "main p", "Dins de «Patufets»."
    post gestio_menu_entries_path, params: {menu_entry: {area: "menu", parent_id: menu_entries(:patufets).id, name_ca: "Fotos", name_ja: "写真", link: "", other_link: "https://example.com/fotos"}}
    entry = MenuEntry.last
    patch gestio_menu_entry_path(entry), params: {menu_entry: {name_ca: "Imatges", name_ja: "画像", link: "", other_link: "https://example.com/fotos"}}

    get "/ja"
    assert_select "header li li a[href='https://example.com/fotos']", "画像"
    get edit_gestio_menu_entry_path(entry)
    assert_select "input[name='menu_entry[other_link]'][value='https://example.com/fotos']"
  end

  test "an entry without a name, or with a link that runs, is refused next to the field" do
    assert_no_difference -> { MenuEntry.count } do
      post gestio_menu_entries_path, params: {menu_entry: {area: "legal", name_ca: "x", name_ja: "", link: "", other_link: "javascript:alert(1)"}}
    end
    assert_response :unprocessable_content
    assert_select "#name_ja-errors [role=alert]"
    assert_select "#link-errors [role=alert]"
  end

  test "an entry is taken out with those below it, and the pages stay" do
    delete gestio_menu_entry_path(menu_entries(:footer_qui_som))
    delete gestio_menu_entry_path(menu_entries(:patufets))

    assert_not MenuEntry.exists?(name_ca: "Programació")
    get "/qui-som"
    assert_response :success
    assert_select "footer a[href='https://x.com/casaltokyo']"
    assert_select "footer a[href='/qui-som']", count: 0
  end

  test "an entry whose page does not exist yet keeps its place without a link" do
    get "/"

    assert_select "header a:not([href])", "Contacte"
    assert_select "header a[href='/blog']", "Notícies"
    get gestio_menu_entries_path
    assert_select "##{dom_id menu_entries(:contacte)}", /la pàgina encara no es veu/
  end

  private

  def dom_id(...) = ActionView::RecordIdentifier.dom_id(...)

  def names
    get "/"
    css_select("header nav").first.css("> ul > li").map { it.text.squish }
  end
end
