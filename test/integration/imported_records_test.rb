require "test_helper"
require_relative "../support/old_site"

class ImportedRecordsTest < ActionDispatch::IntegrationTest
  include OldSite

  setup do
    ImportedRecord.delete_all
    sign_in members(:anna)
    import posts: [old_post("una", "Una"), old_post("dues", "Dues", paragraph("Bon dia"), paragraph(words("Dos", {type: "ANCHOR"})))]
    @post = here("una").record
    write "La nostra"
    import posts: [old_post("una", "La seva", paragraph("Des de la web antiga"))]
  end

  test "the list has what waits for a decision and what somebody has to look at" do
    get gestio_imported_records_path

    assert_select "main li h2", 2
    assert_select "##{dom_id(here("una"))}" do
      assert_select "a[href='#{gestio_imported_record_path(here("una"))}']", "Compara'ls i tria"
      assert_select "form", 0
    end
    assert_select "##{dom_id(here("dues"))} li", /mateix text: Dos/

    form = css_select("##{dom_id(here("dues"))} form").first
    delete form["action"], params: {digest: form.at_css("input[name=digest]")["value"]}
    follow_redirect!
    assert_select "main li h2", 1
  end

  test "a note that nobody had on the screen is not put away with the others" do
    seen = here("dues").notes_digest
    here("dues").update! notes: [*here("dues").notes, {reason: "settings_changed", detail: "Dues"}]
    delete gestio_imported_record_notes_path(here("dues")), params: {digest: seen}

    assert_match(/Mentrestant/, flash[:alert])
    assert_equal 2, here("dues").notes.size
  end

  test "an activity and a page can be compared too" do
    [activities(:chestnuts), pages(:about)].each do |record|
      row = ImportedRecord.create!(source: "wix", outside_id: record.id, record:, language: "ca", text_digest: "x", theirs: {title: "Seva", blocks: [{kind: "columns", count: "2", columns: [[{kind: "text", body: "<p>Dins</p>"}], []]}]})
      get gestio_imported_record_path(row)
      assert_select "section[aria-labelledby=theirs]", /Dins/
      post gestio_imported_record_choice_path(row), params: {seen: record.newest_edition("ca").mark, digest: "x"}
      assert_redirected_to polymorphic_path([:gestio, record, :text], language: "ca")
    end
  end

  test "both texts are there to compare, and ours can stay" do
    get gestio_imported_record_path(here("una"))
    assert_equal ["La nostra", "La seva"], css_select("article h3").map(&:text)
    assert_select "section[aria-labelledby=theirs] article", /Des de la web antiga/

    2.times { send_form "ours" }
    assert_not here("una").undecided?
    assert_match(/Mentrestant/, flash[:alert])
    post gestio_imported_record_choice_path(here("una")), params: {seen: @post.reload.newest_edition("ca").mark, digest: here("una").text_digest}
    assert_match(/Mentrestant/, flash[:alert])
    assert_equal "La nostra", @post.reload.live_edition("ca").title
    get gestio_imported_record_path(here("una"))
    assert_response :not_found
  end

  test "the text of the old site becomes the draft, and the next import follows it again" do
    get gestio_imported_record_path(here("una"))
    send_form "theirs"

    assert_redirected_to gestio_post_text_path(@post, "ca")
    assert_equal ["La nostra", "La seva", members(:anna)], @post.reload.then { [it.live_edition("ca").title, it.draft_edition("ca").title, it.draft_edition("ca").saved_by] }
    assert here("una").untouched?
    assert_not here("una").undecided?
  end

  test "a text that changed after somebody read it is not decided from there" do
    seen, digest = @post.reload.newest_edition("ca").mark, here("una").text_digest
    write "Més nostra"
    %i[post delete].each do |way|
      public_send way, gestio_imported_record_choice_path(here("una")), params: {seen:, digest:}
      assert_changed
    end

    import posts: [old_post("una", "Encara més seva")]
    post gestio_imported_record_choice_path(here("una")), params: {seen: @post.reload.newest_edition("ca").mark, digest:}
    assert_changed
    delete gestio_imported_record_choice_path(here("una")), params: {seen: @post.newest_edition("ca").mark, digest:}
    assert_changed
  end

  test "a text that was taken off the site here can stay away" do
    @post.reload.withdraw("ca", seen: @post.newest_edition("ca").mark)
    get gestio_imported_record_path(here("una"))
    send_form "ours"
    assert_not here("una").undecided?
  end

  test "a text that was taken off the site here can still come back from there" do
    @post.reload.withdraw("ca", seen: @post.newest_edition("ca").mark)
    get gestio_imported_record_path(here("una"))
    assert_select "section[aria-labelledby=ours]", /s'ha tret/

    post gestio_imported_record_choice_path(here("una")), params: {seen: "", digest: here("una").text_digest}
    assert_equal "La seva", @post.reload.draft_edition("ca").title
  end

  private

  def send_form(side)
    @form = css_select("section[aria-labelledby=#{side}] form").first || @form
    post @form["action"], params: @form.css("input[type=hidden]").to_h { [it["name"], it["value"]] }
  end

  def assert_changed
    assert_redirected_to gestio_imported_records_path
    assert_match(/Mentrestant/, flash[:alert])
    assert here("una").undecided?
    assert_nil @post.reload.draft_edition("ca")
  end

  def write(title) = @post.reload.save_draft("ca", seen: @post.newest_edition("ca").mark, by: nil, title:, blocks: [{kind: "text", body: "<p>Aquí</p>"}]).publish(by: nil)
  def dom_id(record) = ActionView::RecordIdentifier.dom_id(record)
end
