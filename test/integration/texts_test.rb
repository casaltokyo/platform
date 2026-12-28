require "test_helper"
require "support/forgery_protection"
require "support/query_count"

class TextsTest < ActionDispatch::IntegrationTest
  include ForgeryProtection
  include QueryCount

  setup do
    @page, @post = pages(:about), posts(:calcotada)
    sign_in members(:anna)
  end

  test "a new post has a draft, an address made from its title, and nobody sees it" do
    post gestio_posts_path, params: {edition: {title: "Sant Jordi 2027", language: "ca"}}
    created = Post.last

    assert_redirected_to gestio_post_text_path(created, "ca")
    assert_equal "/blog/sant-jordi-2027", created.path
    follow_redirect!
    assert_select "h1", "Sant Jordi 2027"
    assert_select "#text-ca lexxy-editor", 1
    get created.path
    assert_response :not_found
  end

  test "a new page without a title is refused next to the field" do
    assert_no_difference -> { Page.count } do
      post gestio_pages_path, params: {edition: {title: " ", language: "ca"}}
    end
    assert_response :unprocessable_content
    assert_select "#title-errors [role=alert]", "no pot estar en blanc"
  end

  test "opening the editor of a live text writes nothing" do
    assert_no_difference(-> { Edition.count }) { get gestio_post_text_path(@post, "ca") }

    assert_select "input[name=title][value='Calçotada']"
    assert_select "input[name=seen][value='#{editions(:calcotada_ca).mark}']"
    assert_select "lexxy-editor[value*='Porta un davantal.']"
  end

  test "saving writes a draft, answers with its new mark, and leaves the web as it was" do
    save "Calçotada nova", seen: seen_in_editor

    assert_response :success
    draft = @post.reload.draft_edition("ca")
    assert_equal draft.mark, response.headers["Text-Mark"]
    assert_select "turbo-stream[target=text-actions-ca]", /Descarta l'esborrany/
    assert_equal members(:anna), draft.saved_by
    get @post.path
    assert_select "h1", "Calçotada"
  end

  test "Publica shows on the web what is on the screen, and the version before can come back" do
    save "Calçotada nova", seen: seen_in_editor, to: gestio_post_text_publication_path(@post, "ca")
    assert_redirected_to gestio_post_text_path(@post, "ca")
    follow_redirect!
    assert_select "[role=status]", "Publicat. A la web es veurà d'aquí a uns segons."
    get @post.path
    assert_select "h1", "Calçotada nova"

    get gestio_post_text_editions_path(@post, "ca")
    assert_equal ["Calçotada nova", "Calçotada"], css_select("main li h2").map(&:text)
    get gestio_post_text_edition_path(@post, "ca", editions(:calcotada_ca))
    assert_select "article", /Porta un davantal/
    post gestio_post_text_edition_return_path(@post, "ca", editions(:calcotada_ca))
    get @post.path
    assert_select "h1", "Calçotada"
  end

  test "every line of the title of the home page is shown" do
    home = pages(:home)
    home.save_draft("ca", seen: home.newest_edition("ca").mark, by: members(:anna), title: "Una\nDues\nTres", blocks: []).publish(by: members(:anna))
    get root_path

    assert_equal "Una Dues Tres", css_select("h1").text.squish
  end

  test "there is no link to the site while it is off" do
    get gestio_post_text_path(@post, "ca")
    assert_select "#text-actions-ca a[href='#{@post.path}']"
    parts(:public_site).switch_off
    get gestio_post_text_path(@post, "ca")
    assert_select "#text-actions-ca"
    assert_select "#text-actions-ca a[href='#{@post.path}']", count: 0
  end

  test "Publica without a title saves the rest and says what is missing next to it" do
    save "", seen: seen_in_editor, to: gestio_post_text_publication_path(@post, "ca")

    assert_response :unprocessable_content
    assert_select "turbo-stream[target=title-errors-ca]" do
      assert_includes response.body, "no pot estar en blanc"
    end
    assert_equal ["Text nou"], @post.reload.draft_edition("ca").blocks.map { it.body.to_plain_text }
    assert_equal "Calçotada", @post.live_edition("ca").title
  end

  test "publishing a post with a date in the future says that it is not seen yet" do
    @post = posts(:later)
    save "Encara no", seen: seen_in_editor, to: gestio_post_text_publication_path(@post, "ca")
    follow_redirect!

    assert_select "[role=status]", "Publicat, però a la web encara no es veu. Més avall diu per què."
    assert_select "#settings", /Es veurà a partir del 1 de gener de 2126/
  end

  test "the second member to save is told who saved before, and only the line of the state changes" do
    seen = seen_in_editor
    save("De l'Anna", seen:)
    sign_in members(:bernat)
    save("Del Bernat", seen:)

    assert_response :conflict
    assert_select "turbo-stream", 1
    assert_select "turbo-stream[target=status-ca]", /Anna Prova ha canviat o publicat aquest text/
    assert_equal "De l'Anna", @post.reload.draft_edition("ca").title
  end

  test "a session that ended is told without leaving the page, and nothing is saved" do
    seen = seen_in_editor
    members(:anna).identity.sessions.destroy_all
    save("Tard", seen:)

    assert_response :unauthorized
    assert_select "turbo-stream[target=status-ca]", /la sessió s'ha tancat/
    assert_nil @post.reload.draft_edition("ca")
  end

  test "a language without text begins with a copy of the other one" do
    @post = posts(:only_catalan)
    get gestio_post_text_path(@post, "ja")

    assert_select "#note-ja", /Aquí hi ha una còpia del text en Català/
    assert_select "#text-ja input[name=title][value='Taller de cuina']"
    assert_select "lexxy-editor[value*='Cuinem junts.']"
    fields = css_select("#text-ja input[name=seen], #text-ja input[name=translated_from]").to_h { [it["name"], it["value"].to_s] }
    patch gestio_post_text_path(@post, "ja"), params: {**fields, title: "料理教室"}
    assert_equal editions(:only_catalan_ca), @post.reload.draft_edition("ja").source
    assert_not @post.draft_edition("ja").outdated?
  end

  test "a translation begun from a text that changed meanwhile is behind from the start" do
    @post = posts(:only_catalan)
    get gestio_post_text_path(@post, "ja")
    read = css_select("input[name=translated_from]").first["value"]
    save "Taller nou", seen: editions(:only_catalan_ca).mark
    patch gestio_post_text_path(@post, "ja"), params: {seen: "", translated_from: read, beside: read, title: "料理教室"}

    assert_response :success
    assert_predicate @post.reload.draft_edition("ja"), :outdated?
    # What this screen shows next to it, and not what somebody else has saved.
    assert_select "turbo-stream[target=note-ja] button[value='#{read}']", "Ja està al dia"
  end

  test "a save repeated by the same screen because its answer was lost is no conflict" do
    seen = seen_in_editor
    opened = css_select("input[name=opened]").first["value"]
    repeat = ->(opened, title) { patch gestio_post_text_path(@post, "ca"), params: {seen:, opened:, title:} }
    repeat.call opened, "Una"
    repeat.call opened, "Una i mitja"
    assert_response :success
    assert_equal "Una i mitja", @post.reload.draft_edition("ca").title

    repeat.call "another screen", "Altra"
    assert_response :conflict
  end

  test "a block whose text is missing is refused, and what is live stays whole" do
    patch gestio_post_text_publication_path(@post, "ca"), params: {seen: seen_in_editor, title: "Buida", blocks: {Block.new_id => {kind: "text"}}}

    assert_response :bad_request

    patch gestio_post_text_publication_path(@post, "ca"), params: {seen: seen_in_editor, title: "Buida", blocks: {Block.new_id => {kind: "gallery", layout: "squares", photo_ids: photos(:hill).id}}}
    assert_response :bad_request
    assert_equal "Calçotada", @post.reload.live_edition("ca").title
  end

  test "a text that somebody else published is not withdrawn by whoever has not seen it" do
    seen_in_editor
    withdraw = css_select("#text-actions-ca button[formaction*=publicacio]").first["formaction"]
    @post.save_draft("ca", seen: @post.newest_edition("ca").mark, by: members(:bernat), title: "Del Bernat", blocks: []).publish(by: members(:bernat))
    delete withdraw

    assert_response :precondition_failed
    assert_select "turbo-stream[target=status-ca]", /No s'ha retirat: Bernat Prova/
    assert_equal "Del Bernat", @post.reload.live_edition("ca").title
  end

  test "changing one language says that the other is behind, until somebody says that it is not" do
    save "Calçotada nova", seen: seen_in_editor
    get gestio_post_text_path(@post, "ja")
    assert_select "div[role=note]", /El text en Català ha canviat/

    mark = {seen: css_select("#text-ja input[name=seen]").first["value"], source: css_select("div[role=note] button[name=source]").first["value"]}
    save "Més nova encara", seen: @post.reload.draft_edition("ca").mark
    patch gestio_post_text_source_check_path(@post, "ja"), params: mark
    follow_redirect!
    assert_select "[role=alert]", /ha tornat a canviar/
    assert_select "div[role=note]", /El text en Català ha canviat/

    patch gestio_post_text_source_check_path(@post, "ja"), params: {**mark, source: css_select("div[role=note] button[name=source]").first["value"]}
    follow_redirect!
    assert_select "div[role=note]", count: 0
    assert_select "nav a[aria-current=page]", /Publicat\s*\z/
  end

  test "a draft is given up, and what was live stays" do
    save "Calçotada nova", seen: seen_in_editor
    delete gestio_post_text_path(@post, "ca"), params: {seen: "old"}
    assert_response :conflict
    delete gestio_post_text_path(@post, "ca"), params: {seen: @post.reload.draft_edition("ca").mark}

    assert_redirected_to gestio_post_text_path(@post, "ca")
    assert_nil @post.reload.draft_edition("ca")
    assert_equal "Calçotada", @post.live_edition("ca").title
  end

  test "giving up the only text of a record leads to the list" do
    created = Post.create!
    draft = created.save_draft("ca", seen: nil, by: nil, title: "Sola", blocks: [])
    delete gestio_post_text_path(created, "ca"), params: {seen: draft.mark}

    assert_redirected_to gestio_posts_path
  end

  test "an earlier text of an activity that lost its page does not come back" do
    dinner = activities(:dinner)
    earlier = dinner.live_edition("ca")
    dinner.save_draft("ca", seen: earlier.mark, by: members(:anna), title: "Nou", blocks: []).publish(by: members(:anna))
    dinner.update_columns kind_name: "internal"
    post gestio_activity_text_edition_return_path(dinner, "ca", earlier)

    assert_equal "Aquella versió ja no es pot publicar, i no ha canviat res.", flash[:alert]
    assert_predicate earlier.reload, :archived?
  end

  test "the text of the home page is not withdrawn" do
    delete gestio_page_text_publication_path(pages(:home), "ca")
    follow_redirect!

    assert_select "[role=alert]", /pàgina d'inici/
    assert pages(:home).live_edition("ca")
  end

  test "a page called like a part of the application gets an address with a number" do
    post gestio_pages_path, params: {edition: {title: "Activitats", language: "ca"}}

    assert_equal "/activitats-2", Page.last.path
  end

  test "the list shows fifty, first those without a date" do
    drafts = Array.new(51) { Post.create! }
    get gestio_posts_path
    assert_select "main ul > li h2", 50
    get gestio_posts_path(page: 2)
    assert_select "main ul > li h2", Post.count - 50
    assert_select "main ul > li a[href='#{gestio_post_text_path(@post, "ca")}']"
    assert_select "main ul > li a[href^='#{gestio_post_path(drafts.first)}/']"
  end

  test "whoever signs in again gets a new token for the page that stayed open" do
    protect_from_forgery do
      save "Tard", seen: ""
      assert_response :forbidden
      token = response.headers["X-CSRF-Token"]
      patch gestio_post_text_path(@post, "ca"), params: {seen: editions(:calcotada_ca).mark, title: "A temps"}, headers: {"X-CSRF-Token" => token}
      assert_response :success
    end
    assert_equal "A temps", @post.reload.draft_edition("ca").title
  end

  test "a text withdrawn from one language leaves the other at its address" do
    delete gestio_post_text_publication_path(@post, "ja", live: @post.live_edition("ja").mark)
    get "/ja#{@post.path}"

    assert_select "h1", "Calçotada"
  end

  test "a page moves, and an address that leads elsewhere asks first" do
    patch gestio_page_path(@page), params: {settings_read: @page.reload.settings_read, path: "nosaltres", text_language: "ca"}
    assert_redirected_to gestio_page_text_path(@page, "ca")
    assert_equal "/nosaltres", @page.reload.path

    other = Page.create!
    other.save_draft("ca", seen: nil, by: nil, title: "Una altra", blocks: [])
    patch gestio_page_path(other), params: {settings_read: other.reload.settings_read, path: "qui-som", text_language: "ca"}
    assert_response :unprocessable_content
    assert_select "#path-errors", /\/qui-som ara porta a «Qui som\?»/
    assert_select "input[name=take]"
    patch gestio_page_path(other), params: {settings_read: other.reload.settings_read, path: "qui-som", take: "1", text_language: "ca"}
    assert_equal "/qui-som", other.reload.path
  end

  test "the date and the author of a post change together with its address, or none does" do
    patch gestio_post_path(@post), params: {settings_read: @post.reload.settings_read, path: "../entra", record: {author: "Un altre", published_at: "2026-03-01T10:00"}}
    assert_response :unprocessable_content
    assert_equal "Anna Prova", @post.reload.author

    patch gestio_post_path(@post), params: {settings_read: @post.reload.settings_read, path: "calcotada", record: {author: "Un altre", published_at: "2026-03-01T10:00"}}
    assert_equal ["Un altre", Time.zone.local(2026, 3, 1, 10)], [@post.reload.author, @post.published_at]

    patch gestio_post_path(@post), params: {settings_read: @post.reload.settings_read, path: "calcotada", record: {published_at: ""}}
    assert_select "#published-at-errors", /no pot estar en blanc/
  end

  test "a short address is added and taken away, and one that is taken is refused" do
    post gestio_page_short_addresses_path(@page), params: {short_path: "/junta", text_language: "ca"}
    get "/junta"
    assert_redirected_to "/qui-som"

    post gestio_page_short_addresses_path(@page), params: {short_path: "/calcotada2026", text_language: "ca"}
    assert_response :unprocessable_content
    assert_select "#short-path-errors", /\/calcotada2026 ara porta a «Calçotada»/
    assert_select "#path-errors [role=alert]", count: 0

    delete gestio_page_short_address_path(@page, @page.addresses.short.sole, text_language: "ca")
    get "/junta"
    assert_response :not_found
  end

  test "a page is hidden and shown again" do
    delete gestio_page_visibility_path(@page)
    get "/qui-som"
    assert_response :not_found
    post gestio_page_visibility_path(@page)
    get "/qui-som"
    assert_response :success
  end

  test "the home page cannot be hidden" do
    delete gestio_page_visibility_path(pages(:home))
    follow_redirect!

    assert_select "[role=alert]", /pàgina d'inici/
    get "/"
    assert_response :success
  end

  test "a page that the menu needs is not deleted, and says why" do
    delete gestio_page_path(@page)
    follow_redirect!
    assert_select "[role=alert]", /el menú o el peu hi porten/

    delete gestio_post_path(@post)
    assert_redirected_to gestio_posts_path
    assert_equal "«Calçotada» s'ha esborrat.", flash[:notice]
    assert_not Post.exists?(@post.id)
  end

  test "Duplica opens the copy" do
    post gestio_post_duplicate_path(@post)
    follow_redirect!

    assert_select "[role=status]", /S'ha fet una còpia/
    assert_select "input[name=path][value='calcotada-2']"
  end

  test "the lists of the workspace ask the database the same for few records and for many" do
    get gestio_posts_path
    assert_select "main ul > li h2", Post.count
    many = queries { get gestio_posts_path }
    Post.where.not(id: [@post.id, posts(:later).id]).destroy_all

    assert_equal queries { get gestio_posts_path }, many
  end

  test "a kind of block that does not exist is refused" do
    path = new_gestio_post_text_block_path(@post, "ca", kind: "text", into: "blocks-ca")
    get path
    assert_select "turbo-stream[target=blocks-ca] template"

    get path.sub("nou/text", "nou/edition")
    assert_response :not_found
  end

  test "what is between the marks of a column is saved in it" do
    columns, inside, after = Array.new(3) { Block.new_id }
    patch gestio_post_text_path(@post, "ca"), params: {seen: seen_in_editor, title: "Calçotada", blocks: {
      columns => {kind: "columns", count: "2"},
      "#{columns}-0" => {opens: columns}, "#{columns}-0-end" => {closes: columns},
      "#{columns}-1" => {opens: columns}, inside => {kind: "button", label: "Vine", link: "/contacte", colour: "yellow", place: "left"}, "#{columns}-1-end" => {closes: columns},
      after => {kind: "gallery", layout: "squares", photo_ids: ["", photos(:sun).id, photos(:hill).id]}
    }}

    assert_response :success
    draft = @post.reload.draft_edition("ca")
    assert_equal [columns, after], draft.blocks_in.map(&:id)
    assert_equal [[], [inside]], [0, 1].map { draft.blocks_in(columns, it).map(&:id) }
    assert_equal [photos(:sun), photos(:hill)], draft.blocks.last.photos
  end

  test "the editor shows the layout and the size that a block has, and keeps them" do
    gallery, picture = Block.new_id, Block.new_id
    patch gestio_post_text_path(@post, "ca"), params: {seen: seen_in_editor, title: "Calçotada", blocks: {
      gallery => {kind: "gallery", layout: "whole", photo_ids: [photos(:sun).id]}, picture => {kind: "picture", photo_id: photos(:sun).id, caption: "", link: "", size: "medium"}
    }}
    assert_response :success

    get gestio_post_text_path(@post, "ca")
    assert_select "[name='blocks[#{gallery}][layout]'] option[selected][value=whole]", 1
    assert_select "[name='blocks[#{picture}][size]'] option[selected][value=medium]", 1
    assert_equal ["whole", "medium"], [@post.reload.draft_edition("ca").blocks.first.layout, @post.draft_edition("ca").blocks.last.size]
  end

  test "Publica says next to a block what it misses" do
    button = Block.new_id
    patch gestio_post_text_publication_path(@post, "ca"), params: {seen: seen_in_editor, title: "Calçotada", blocks: {button => {kind: "button", label: "", link: "contacte", colour: "black", place: "left"}}}

    assert_response :unprocessable_content
    assert_select "turbo-stream[target=errors-#{button}] [role=alert]", 2
    assert_select "turbo-stream[target=status-ca] [role=alert]", /No s'ha publicat/
    patch gestio_post_text_path(@post, "ca"), params: {seen: @post.reload.draft_edition("ca").mark, title: "Calçotada", blocks: {button => {kind: "button", label: "Vine", link: "/contacte", colour: "black", place: "left"}}}
    assert_select "turbo-stream[target=errors-#{button}]"
    assert_select "[role=alert]", count: 0
  end

  test "saving one language tells the other, that is next to it, that it is behind" do
    save "Calçotada nova", seen: seen_in_editor

    assert_select "turbo-stream[target=note-ja] button[value='#{@post.reload.draft_edition("ca").reading}']", "Ja està al dia"
    assert_select "turbo-stream[target=states-ja]", /Endarrerit/
    assert_select "turbo-stream[target=tab-states-ja]", /Endarrerit/
    assert_select "turbo-stream[target=beside-ja] input[value='#{@post.draft_edition("ca").reading}']"
    assert_select "turbo-stream[target=note-ca]"
    assert_select "turbo-stream[target=note-ca] button", count: 0
  end

  test "the settings of a post published now keep its date" do
    post = Post.create!.tap { it.move_to "/blog/nova" }
    travel_to Time.current.beginning_of_minute + 30.5
    post.edition_published
    published = post.reload.published_at
    get gestio_post_text_path(post, "ca")
    patch gestio_post_path(post), params: {settings_read: post.reload.settings_read, path: "nova", record: {author: "Un altre", published_at: css_select("input[type=datetime-local]").sole["value"]}}

    assert_equal ["Un altre", published], [post.reload.author, post.published_at]
  end

  test "saving a translation tells that somebody has changed the other text, and confirms only the one on the screen" do
    get gestio_post_text_path(@post, "ja")
    fields = css_select("#text-ja input[name=seen], #text-ja input[name=beside]").to_h { [it["name"], it["value"]] }
    save "Calçotada nova", seen: seen_in_editor
    patch gestio_post_text_path(@post, "ja"), params: {**fields, title: "新しい"}

    assert_response :success
    assert_not_equal @post.reload.draft_edition("ca").reading, fields["beside"]
    assert_select "turbo-stream[target=note-ja] button[value='#{fields["beside"]}']", "Ja està al dia"
    assert_select "turbo-stream[target=discard-place-ca] button"
    assert_select "turbo-stream button#withdraw-ca", count: 0
  end

  test "Publica without a change leaves the text as it is" do
    get gestio_post_text_path(@post, "ca")
    fields = css_select("#text-ca [name^='blocks[']").to_h { [it["name"], it["value"].to_s] }
    patch gestio_post_text_publication_path(@post, "ca"), params: {seen: editions(:calcotada_ca).mark, title: "Calçotada", **fields.except(*fields.keys.grep(/hidden/))}

    assert_response :see_other
    assert_equal editions(:calcotada_ca), @post.reload.live_edition("ca")
    assert_not @post.live_edition("ja").outdated?
  end

  test "the poster of a post is one of the photos that may be chosen" do
    patch gestio_post_path(@post), params: {settings_read: @post.reload.settings_read, path: "calcotada", record: {author: "", published_at: "2026-02-01T12:00", poster_id: photos(:hill).id}}
    assert_equal photos(:hill), @post.reload.poster
    patch gestio_post_path(@post), params: {settings_read: @post.reload.settings_read, path: "calcotada", record: {author: "", published_at: "2026-02-01T12:00", poster_id: ""}}
    assert_nil @post.reload.poster

    gone = photos(:hill).id
    photos(:hill).destroy!
    patch gestio_post_path(@post), params: {settings_read: @post.reload.settings_read, path: "calcotada", record: {author: "Anna", published_at: "2026-02-01T12:00", poster_id: gone}}
    assert_equal ["Anna", nil], @post.reload.values_at(:author, :poster_id)
  end

  test "a participant and a visitor find nothing here" do
    [identities(:carla), nil].each do |person|
      reset!
      sign_in person if person
      get gestio_post_text_path(@post, "ca")
      assert_response person ? :not_found : :see_other
      delete gestio_post_path(@post)
      assert Post.exists?(@post.id)
    end
  end

  private

  def seen_in_editor
    get gestio_post_text_path(@post, "ca")
    css_select("#text-ca input[name=seen]").first["value"]
  end

  def save(title, seen:, to: gestio_post_text_path(@post, "ca"))
    patch to, params: {seen:, title:, blocks: {Block.new_id => {kind: "text", body: "<p>Text nou</p>"}}}
  end
end
