require "test_helper"

class PreviewsTest < ActionDispatch::IntegrationTest
  setup do
    @post = posts(:calcotada)
    @link = give
  end

  test "a link shows the draft as it is at each moment, and says so" do
    get preview_path(secret: @link.secret)
    assert_response :success
    assert_select "h1", "Calçotada"

    write "Calçotada nova"
    get preview_path(secret: @link.secret)

    assert_select "h1", "Calçotada nova"
    assert_select "main [role=note]", /Esborrany\..*funciona fins al/m
    assert_select "a", text: "Torna a l'editor", count: 0
    get post_path(slug: "calcotada")
    assert_select "h1", "Calçotada"
  end

  test "the link to an activity that becomes internal shows nothing any more" do
    activity = activities(:secret)
    link = give(activity)
    get preview_path(secret: link.secret)
    assert_select "h1", "Una sorpresa"

    activity.rates.destroy_all
    activity.reload.update! kind_name: "internal"
    get preview_path(secret: link.secret)
    assert_response :not_found
  end

  test "a preview is never stored, never listed, and gives no address to search engines" do
    get preview_path(secret: @link.secret)

    assert_equal "no-store", response.headers["cache-control"]
    assert_equal "noindex", response.headers["x-robots-tag"]
    assert_select "title"
    assert_select "link[rel=canonical], meta[property]", count: 0
  end

  test "the other language keeps the link, and shows the text there is" do
    get preview_path(secret: @link.secret)
    get css_select("header a[hreflang=ja]").first["href"]
    assert_select "h1", "カルソッツパーティー"

    get preview_path(secret: give(posts(:only_catalan)).secret, locale: "ja")
    assert_select "h1", "Taller de cuina"
    assert_select "main [role=note]", 2
  end

  test "a post without a date and a hidden page are shown" do
    post = Post.create!
    post.save_draft "ca", seen: nil, by: nil, title: "Encara sense data", blocks: []
    pages(:about).update! hidden_at: Time.current

    {post => "Encara sense data", pages(:about) => "Qui som?"}.each do |record, title|
      get preview_path(secret: give(record).secret)
      assert_select "h1", title
    end
  end

  test "a link works for 14 days, also before the site is open and after its maker has left" do
    sign_in members(:bernat)
    post gestio_post_preview_links_path(@post, text_language: "ca"), params: {person: "Mercè"}
    link = @post.preview_links.find_by!(person: "Mercè")
    assert members(:bernat).remove(by: members(:anna))
    parts(:public_site).switch_off
    reset!

    travel 14.days
    get preview_path(secret: link.secret)
    assert_response :success
    assert_select "h1", "Calçotada"
    assert_select "main a[href*=blog]", count: 0

    travel 1.day
    get preview_path(secret: link.secret)
    assert_response :not_found
  end

  test "a list of posts in a preview leads nowhere before the site is open" do
    @post.save_draft("ca", seen: @post.newest_edition("ca").mark, by: nil, title: "Calçotada", blocks: [{kind: "list", source: "posts", count: "4"}])
    link = give
    get preview_path(secret: link.secret)
    assert_select "main li a[href*=blog]"

    parts(:public_site).switch_off
    get preview_path(secret: link.secret)
    assert_select "main li", minimum: 1
    assert_select "main li a[href]", count: 0
  end

  test "a draft that has only been begun can be looked at" do
    [pages(:home), pages(:about), @post].each do |record|
      blocks = Block::OF_PAGES.map { |kind| {kind:} }
      record.save_draft("ca", seen: record.newest_edition("ca").mark, by: nil, title: "", blocks:)
      assert_equal Block::OF_PAGES.size, record.reload.draft_edition("ca").blocks.size
      get preview_path(secret: give(record).secret)

      assert_response :success, record.path
      assert_select "h1", ""
    end
  end

  test "nothing else opens a draft" do
    [{}, {secret: "x"}, {secret: give(task: "teacher_sheet").secret}].each do |params|
      get preview_path(params)
      assert_response :not_found
    end

    get post_preview_path(post_id: @post)
    assert_redirected_to sign_in_path
    sign_in identities(:carla)
    get post_preview_path(post_id: @post)
    assert_response :not_found
  end

  test "any member sees the links that are open, with their last day, and cancels one" do
    old = give(person: "Joan", expires_at: 1.minute.from_now)
    other = give(posts(:only_catalan), person: "Mercè")
    travel 2.minutes
    sign_in members(:bernat)
    get gestio_post_text_path(@post, "ca")

    assert_select "#settings li", text: /Dolors.*L'ha fet Anna/m, count: 1
    assert_select "#settings", {text: /Joan|Mercè/, count: 0}
    address = css_select("#settings input[readonly]").sole["value"]
    get address
    assert_response :success

    [old, other].each do |link|
      delete gestio_post_preview_link_path(@post, link)
      assert_response :not_found
    end
    delete gestio_post_preview_link_path(@post, @link, text_language: "ca")
    assert_redirected_to gestio_post_text_path(@post, "ca")
    assert_equal members(:bernat), @link.reload.cancelled_by
    get address
    assert_response :not_found
  end

  test "a link without a name is refused next to the field" do
    sign_in members(:anna)

    assert_no_difference -> { PersonalLink.count } do
      post gestio_post_preview_links_path(@post, text_language: "ca"), params: {person: " "}
    end
    assert_response :unprocessable_content
    assert_select "#person-errors", /./
  end

  test "the address that is given is in the language that was open" do
    sign_in members(:anna)
    get gestio_post_text_path(@post, "ja")

    assert_match %r{/ja/esborrany\?secret=}, css_select("#settings input[readonly]").sole["value"]
  end

  test "a member looks at the draft from the editor, and goes back to it" do
    write "Calçotada nova"
    sign_in members(:anna)
    get gestio_post_text_path(@post, "ca")
    get css_select("#text-actions-ca a").find { it.text == "Mira com queda" }["href"]

    assert_select "h1", "Calçotada nova"
    assert_select "main a[href='#{gestio_post_text_path(@post, "ca")}']", "Torna a l'editor"
    get css_select("header a[hreflang=ja]").first["href"]
    assert_select "main a[href='#{gestio_post_text_path(@post, "ja", locale: nil)}']"
  end

  test "the links go with the record" do
    assert_difference(-> { PersonalLink.count }, -1) { @post.destroy! }
    get preview_path(secret: @link.secret)
    assert_response :not_found
  end

  private

  def give(subject = @post, person: "Dolors", task: "preview", expires_at: 14.days.from_now)
    PersonalLink.create!(task:, subject:, person:, expires_at:, added_by: members(:anna))
  end

  def write(title) = @post.save_draft("ca", seen: @post.newest_edition("ca").mark, by: nil, title:, blocks: [])
end
