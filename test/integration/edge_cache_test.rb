require "test_helper"
require "support/forgery_protection"
require "support/sample_pages"
require "support/sample_photos"

class EdgeCacheTest < ActionDispatch::IntegrationTest
  include ForgeryProtection
  include SamplePages
  include SamplePhotos

  STORED = "max-age=0, public, s-maxage=86400"

  # What a route with a parameter is visited with, by the name of the route.
  ALBUM = ActiveRecord::FixtureSet.identify(:castanyada, :string)
  CONTACT, FAMILY = %i[merce patufet].map { ActiveRecord::FixtureSet.identify(it, :string) }
  MANUAL = ActiveRecord::FixtureSet.identify(:winter_dinner, :string)
  SAMPLES = {
    "edit_gestio_album_photo" => {album_id: ALBUM, id: "none"},
    "edit_gestio_correction" => {id: ActiveRecord::FixtureSet.identify(:calcotada_title, :string)},
    "gestio_correction" => {id: ActiveRecord::FixtureSet.identify(:calcotada_title, :string)},
    "edit_gestio_expense" => {id: ActiveRecord::FixtureSet.identify(:cups, :string)},
    "edit_gestio_glossary_entry" => {id: "none"},
    "edit_gestio_series" => {id: ActiveRecord::FixtureSet.identify(:chestnut_party, :string)},
    "edit_child" => {id: ActiveRecord::FixtureSet.identify(:pau, :string)},
    "gestio_term" => {id: ActiveRecord::FixtureSet.identify(:autumn_2126, :string)},
    "edit_gestio_venue" => {id: ActiveRecord::FixtureSet.identify(:hall, :string)},
    "activities_page" => {page: 2},
    "activity" => {slug: "castanyada-2126"},
    "gallery" => {slug: "passejada-2026"},
    "edit_gestio_pack_offer" => {id: ActiveRecord::FixtureSet.identify(:private_5, :string)},
    "gestio_lesson_pack" => {id: ActiveRecord::FixtureSet.identify(:offered, :string)},
    "gestio_outside_entity" => {id: ActiveRecord::FixtureSet.identify(:friends, :string)},
    "gestio_reimbursement" => {id: ActiveRecord::FixtureSet.identify(:spring, :string)},
    "outside_expense" => {id: "none"},
    "places" => {slug: "castanyada-2126"},
    "new_booking" => {slug: "castanyada-2126"},
    "gestio_album" => {id: ALBUM},
    "gestio_newsletter_issue_preview" => {newsletter_issue_id: ActiveRecord::FixtureSet.identify(:autumn, :string)},
    "gestio_held_album" => {id: ALBUM},
    "edit_gestio_contact" => {id: CONTACT},
    "edit_gestio_family_child" => {family_id: FAMILY, id: ActiveRecord::FixtureSet.identify(:pau, :string)},
    "gestio_contact" => {id: CONTACT},
    "gestio_family" => {id: FAMILY},
    "new_gestio_contact_merge" => {contact_id: CONTACT},
    "new_gestio_family_child" => {family_id: FAMILY},
    "gestio_conversation" => {id: ActiveRecord::FixtureSet.identify(:question, :string)},
    "gestio_conversation_reading" => {conversation_id: ActiveRecord::FixtureSet.identify(:question, :string)},
    "gestio_imported_record" => {id: ActiveRecord::FixtureSet.identify(:notice, :string)},
    "gestio_expense_reading" => {expense_id: ActiveRecord::FixtureSet.identify(:cups, :string)},
    "gestio_photo_choice" => {id: ALBUM},
    "private_file" => {id: "none"},
    "public_file" => {key: "none"},
    "page" => {path: "qui-som"},
    "post" => {slug: "calcotada"},
    "posts_page" => {page: 2},
    **[["activity", :chestnuts], ["announcement", :concert], ["legal_text", :privacy], ["newsletter_issue", :autumn], ["page", :about], ["post", :calcotada]].each_with_object({}) { |(kind, name), samples|
      text = {"#{kind}_id": ActiveRecord::FixtureSet.identify(name, :string), text_language: "ca"}
      samples["#{kind}_preview"] = text.except(:text_language)
      samples["gestio_#{kind}_text"] = {**text.except(:text_language), language: "ca"}
      samples["new_gestio_#{kind}_text_block"] = {**text, kind: "text"}
      samples["gestio_#{kind}_text_translation"] = {**text, "#{kind}_id": "none"}
      samples["gestio_#{kind}_text_editions"] = text
      samples["gestio_#{kind}_text_photo_check"] = text
      samples["gestio_#{kind}_text_edition"] = {**text, id: ActiveRecord::FixtureSet.identify("#{name}_ca", :string)}
    },
    **%w[accounts budget gallery guest_list guest_notices manual memorandum other_incomes recap supplies tasks ticket_codes].to_h { ["gestio_activity_#{it}", {activity_id: ActiveRecord::FixtureSet.identify(:chestnuts, :string)}] },
    "edit_gestio_activity_budget_line" => {activity_id: ActiveRecord::FixtureSet.identify(:chestnuts, :string), id: ActiveRecord::FixtureSet.identify(:chestnuts, :string)},
    "edit_gestio_activity_shopping_item" => {activity_id: ActiveRecord::FixtureSet.identify(:chestnuts, :string), id: "none"},
    "edit_gestio_activity_supplier" => {activity_id: ActiveRecord::FixtureSet.identify(:chestnuts, :string), id: "none"},
    "gestio_guide" => {id: "noticies"},
    "gestio_manual" => {id: MANUAL},
    "gestio_manual_source" => {manual_id: MANUAL, id: ActiveRecord::FixtureSet.identify(:kitchen_sheet, :string)},
    "gestio_manual_source_stage" => {manual_id: MANUAL, source_id: ActiveRecord::FixtureSet.identify(:kitchen_sheet, :string)},
    **{budget_line: :hall, mail_text: :reminder, manual_task: :cook, shopping_item: :pasta, supplier: :kitchen}.to_h { |kind, name| ["edit_gestio_manual_#{kind}", {manual_id: MANUAL, id: ActiveRecord::FixtureSet.identify(name, :string)}] },
    "gestio_guest_notice" => {id: ActiveRecord::FixtureSet.identify(:thanks, :string)},
    "new_gestio_activity_guest" => {activity_id: ActiveRecord::FixtureSet.identify(:chestnuts, :string)},
    "gestio_activity_refunds" => {activity_id: ActiveRecord::FixtureSet.identify(:chestnuts, :string)},
    "new_gestio_lesson_pack_stop" => {lesson_pack_id: "none"},
    "new_gestio_payment_refund" => {payment_id: "none"},
    "gestio_grant_report_line" => {name: "L2"},
    "gestio_activity_social_post" => {activity_id: ActiveRecord::FixtureSet.identify(:chestnuts, :string)},
    "gestio_social_draft" => {id: ActiveRecord::FixtureSet.identify(:chestnuts_x_ca, :string)},
    "gestio_social_draft_proposal" => {social_draft_id: ActiveRecord::FixtureSet.identify(:chestnuts_x_ca, :string)},
    "gestio_social_post_picture" => {social_post_id: "none", network: "x"},
    "edit_gestio_task" => {id: ActiveRecord::FixtureSet.identify(:buy_chestnuts, :string)},
    "edit_gestio_menu_entry" => {id: ActiveRecord::FixtureSet.identify(:inici, :string)}
  }
  RICH_TEXT = ActionText::RichText

  def self.addresses = SiteAddresses.list(samples: SAMPLES)

  test "a public page is stored for a day at the edge and never in the browser" do
    parts(:newsletter).switch_off
    get root_path

    assert_response :success
    assert_equal STORED, response.headers["cache-control"]
    of_its_form = %w[data_abroad privacy].map { "t-lt-#{LegalText.of(it).id.last 12}" }
    assert_equal ["t-site", "t-pg-#{pages(:home).id.last 12}", *of_its_form].sort, response.headers["cache-tag"].split(",").sort
  end

  test "of all addresses, only public pages may be stored, whoever asks" do
    LegalText.write_missing
    addresses = self.class.addresses
    assert_empty %w[/entra /ja/entra /compte /ja/compte/claus/nova /gestio /gestio/membres] - addresses.map(&:path)
    assert_empty %w[/ /ja /activitats /blog /ja/blog/pagina/2 /blog/calcotada /ja/qui-som] - addresses.select(&:public?).map(&:path)

    [nil, identities(:carla), members(:anna)].each do |person|
      reset!
      sign_in person if person
      addresses.each do |address|
        get address.path
        assert_equal address.public?, storable?, "#{address.path}: #{response.headers["cache-control"]}"
        assert_response :success, address.path if address.public? || (person.is_a?(Member) && address.path.start_with?("/gestio") && address.path.exclude?("/none/"))
      end
      # The session was still open at the end.
      get account_path
      assert_response person ? :success : :see_other
    end
  end

  test "the page of a link that signs in is not stored" do
    code = AccessCode.ask("anna@example.com")

    get access_link_path(secret: code.secret)
    assert_select "main", /anna@example.com/
    assert_equal "no-store", response.headers["cache-control"]
  end

  test "a public page is the same for a visitor, a member and a browser with a cookie of its own" do
    public_addresses.each do |address|
      bodies = [open_session, member, stranger].map do |browser|
        browser.get address.path
        assert_equal 200, browser.response.status
        assert_empty browser.response.headers["set-cookie"].to_s
        browser.response.body
      end

      assert_equal 1, bodies.uniq.size, address.path
    end
  end

  test "a public page holds nothing that belongs to one visitor" do
    protect_from_forgery do
      public_addresses.each do |address|
        get address.path
        assert_response :success
        assert_empty response.cookies
        assert_no_match(/csrf-token|authenticity_token|nonce=/, response.body)
      end

      # The same helpers leave a token anywhere else.
      get sign_in_path
      assert_match(/csrf-token/, response.body)
    end
  end

  test "a form in a public page has no token, and its page may be stored" do
    protect_from_forgery do
      with_sample_pages do
        get "/form"
        assert_select "form"
        assert_no_match(/csrf-token|authenticity_token/, response.body)
        assert storable?
      end
    end
  end

  test "a public page cannot write in the session, and reads nothing from it" do
    with_sample_pages do
      get "/session_reader"
      assert_equal "nil", response.body
      assert_raises(ActionDispatch::Request::Session::DisabledSessionError) { get "/session_writer" }
    end
  end

  test "a public page does not see the cookies of the visitor" do
    with_sample_pages do
      cookies["_other"] = "1"
      get "/cookie_reader"

      assert_equal "[nil, nil, nil]", response.body
    end
  end

  test "a callback that comes before all others sees no visitor either, and its records bring their tags" do
    post = SamplePost.named("a")

    with_sample_pages do
      cookies["_other"] = "1"

      assert_includes tags_of("/early/#{post.id}"), "t-sp-#{post.id.last 12}"
      assert_equal '["a", nil, nil]', response.body
    end
  end

  test "links in a page stay in its language" do
    with_sample_pages do
      {"/address" => "/", "/ja/address" => "/ja"}.each do |path, home|
        get path
        assert_equal home, response.body
      end
    end
  end

  test "redirects, refusals and pages that are missing are not stored" do
    with_sample_pages do
      {"/moved" => 302, "/refused" => 422, "/limited" => 429, "/posts/none" => 404}.each do |path, status|
        get path
        assert_response status
        assert_equal "no-store", response.headers["cache-control"], path
        assert_nil response.headers["cache-tag"], path
      end
    end
  end

  test "a page asked for by a Turbo Frame is not stored" do
    get root_path, headers: {"Turbo-Frame" => "list"}

    assert_response :success
    assert_equal "no-store", response.headers["cache-control"]
  end

  test "a stored page that is still good stays stored" do
    get root_path
    get root_path, headers: {"If-None-Match" => response.headers["etag"]}

    assert_response :not_modified
    assert storable?
  end

  test "a page is the same whatever format the headers ask for" do
    get root_path
    page = response.body

    [{"Accept" => "text/javascript"}, {"Accept" => "application/json"}, {"Accept" => "*/*"}, {"X-Requested-With" => "XMLHttpRequest"}].each do |headers|
      get(root_path, headers:)
      assert_equal page, response.body, headers.inspect
      assert storable?
    end
  end

  test "a page asked for with parameters in the body is not stored" do
    get root_path, env: {"rack.input" => StringIO.new("page=2"), "CONTENT_LENGTH" => "6", "CONTENT_TYPE" => "application/x-www-form-urlencoded"}

    assert_response :success
    assert_equal "no-store", response.headers["cache-control"]
  end

  test "a page with more tags than Cloudflare reads is not stored" do
    with_sample_pages do
      stub_const EdgeCached, :MOST_TAGS, 2 do
        get "/posts"
        assert storable?
        SamplePost.named "a"
        get "/posts"
        assert_equal "no-store", response.headers["cache-control"]
      end
    end
  end

  test "a page carries the tags of the records it shows, and no others" do
    shown, other = %w[a b].map { SamplePost.named it }

    with_sample_pages do
      assert_equal ["t-site", "t-sp-#{shown.id.last 12}"], tags_of("/posts/#{shown.id}").sort
      assert_not_includes tags_of("/posts/#{shown.id}"), "t-sp-#{other.id.last 12}"
      assert_equal 4, tags_of("/posts").size
    end
  end

  test "an empty list has its tag, and the first record purges it" do
    with_sample_pages do
      tags = tags_of("/posts")
      assert_includes tags, "t-sp-list"

      SamplePost.named "a"
      assert_not_empty EdgePurge.pluck(:tag).map { "t-#{it}" } & tags
    end
  end

  test "a change purges the pages that show the record and leaves the others" do
    changed, other = %w[a b].map { SamplePost.named it }

    with_sample_pages do
      pages = ["/posts", "/posts/#{changed.id}", "/posts/#{other.id}"].index_with { tags_of it }
      EdgePurge.delete_all
      changed.update! kind: "c"
      purged = EdgePurge.pluck(:tag).map { "t-#{it}" }

      assert_equal ["/posts", "/posts/#{changed.id}"], pages.select { |_, tags| tags.intersect? purged }.keys
    end
  end

  test "every model that a public page reads purges the pages" do
    public_addresses.each do |address|
      reads = reads_of { get address.path }
      assert_empty without_purge(reads), address.path
      assert_empty without_records(reads), "#{address.path} needs fixtures: what it does with each record was not seen"
    end
  end

  test "the page of a course is purged when its decision ends, also without a change in the course" do
    course = activities(:chestnuts)
    course.update! kind_name: "course"
    path = activity_path(slug: "castanyada-2126")
    reads = reads_of { get path }
    assert_includes reads.keys, CourseDecision
    assert_empty without_purge(reads)

    tags = tags_of(path)
    EdgePurge.delete_all
    decision = course.course_decision
    decision.update_columns due_at: Time.current
    decision.claim
    decision.give_back RuntimeError.new("Another try can help")
    assert_empty EdgePurge.all

    decision.update_columns due_at: Time.current
    decision.claim
    decision.give_back ApplicationGateway::Refused.because(:abandoned)
    assert_not_empty EdgePurge.pluck(:tag).map { "t-#{it}" } & tags
  end

  test "a page with photos is purged when one changes, and reads nothing that does not purge" do
    without_other_photos
    photo, other = [ready_photo, ready_photo]

    with_sample_pages do
      assert_empty without_purge(reads_of { get "/photos" })
      assert_select "img", 2

      pages = ["/photos", "/photos/#{photo.id}", "/photos/#{other.id}"].index_with { tags_of it }
      [-> { photo.update! description_ca: "Un pessebre" }, -> { photo.web_versions.first.update! width: 1 }, -> { photo.destroy! }].each do |change|
        EdgePurge.delete_all
        change.call
        purged = EdgePurge.pluck(:tag).map { "t-#{it}" }
        assert_equal ["/photos", "/photos/#{photo.id}"], pages.select { |_, tags| tags.intersect? purged }.keys
      end
    end
  end

  test "a photo that becomes ready purges the pages that left it out" do
    without_other_photos
    photo = new_photo

    with_sample_pages do
      tags = tags_of("/photos")
      assert_select "img", 0
      photo.claim
      photo.send :work
      # The sizes purge too, but a page that is stored after them still leaves the photo out.
      EdgePurge.delete_all
      photo.finish

      assert photo.reload.ready?
      assert_not_empty EdgePurge.pluck(:tag).map { "t-#{it}" } & tags
    end
  end

  test "a model that does not purge is noticed, also when only a column is read" do
    with_sample_pages do
      assert_equal [Incident], without_purge(reads_of { get "/incidents" })
    end
  end

  test "a route is visited with and without a parameter that it can do without, and needs an example of it" do
    with_routing do |routes|
      routes.draw { scope("(:locale)", locale: /ja/) { get "posts(/:year)", to: "sample_pages#index", as: :posts } }

      assert_equal %w[/posts /ja/posts /posts/2027 /ja/posts/2027].sort, SiteAddresses.list(samples: {"posts" => {year: "2027"}}).map(&:path).sort
      assert_equal %w[/posts /ja/posts], SiteAddresses.list.map(&:path)
      assert_raises(KeyError) { SiteAddresses.list(samples: {}) }
    end
  end

  test "a page that shows several records without the tag of the list is noticed" do
    post = SamplePost.named("a")

    with_sample_pages do
      {"/kinds" => [SamplePost], "/some" => [SamplePost], "/newest" => [SamplePost], "/by_hand" => [SamplePost], "/chosen/#{post.id}" => [SamplePost], "/nobody" => [SamplePost], "/one_and_nobody/#{post.id}" => [SamplePost], "/by_kind" => [], "/one_and_kinds/#{post.id}" => [SamplePost], "/unlisted" => [SamplePost], "/posts" => [], "/posts/#{post.id}" => []}.each do |path, noticed|
        assert_equal noticed, without_purge(reads_of([SamplePost]) { get path }), path
      end
    end
  end

  test "a model that only a join or a condition reads is noticed" do
    SamplePost.named "a"

    with_sample_pages do
      %w[/joined /in_a_condition].each do |path|
        assert_equal [SamplePost], without_purge(reads_of([Part, SamplePost]) { get path }), path
      end
    end
  end

  test "a page that read an empty table is noticed" do
    with_sample_pages do
      pages = %w[/posts /counted /counted_and_listed]
      pages.each { |path| assert_equal [SamplePost], without_records(reads_of([SamplePost]) { get path }), path }
      SamplePost.named "a"
      pages.each { |path| assert_empty without_records(reads_of([SamplePost]) { get path }), path }
    end
  end

  test "pieces that are not read through their owner are noticed" do
    post = SamplePost.named("a")

    with_sample_pages do
      {"/pieces" => [SamplePiece], "/pieces/#{post.id}" => []}.each do |path, noticed|
        assert_equal noticed, without_purge(reads_of([SamplePiece]) { get path }), path
      end
    end
  end

  private

  def public_addresses = self.class.addresses.select(&:public?).tap { assert_not_empty it }

  def storable? = response.headers["cache-control"].to_s.exclude?("no-store")

  # The notice after a change is kept in a session.
  def member
    open_session.tap do |browser|
      browser.sign_in members(:anna)
      browser.patch "/gestio/parts/newsletter", params: {on: "1"}
      assert_not_empty browser.cookies.to_hash
    end
  end

  def stranger = open_session.tap { it.cookies["_other"] = "1" }

  Query = Data.define(:sql, :rows) do
    def rows? = rows.positive? && !figure?

    # A count of an empty table is a row too.
    def figure? = sql.match?(/\ASELECT (COUNT|SUM|MAX|MIN|AVG)\(/)
  end

  # The models of which the page saw no record.
  def without_records(reads)
    reads.reject { |model, queries| queries.any?(&:rows?) || (queries.all?(&:figure?) && model.unscoped.exists?) }.keys
  end

  # The models that the page just visited read, and whose changes would leave its copy as it is.
  def without_purge(reads)
    tags = response.headers["cache-tag"].split(",")
    reads.reject { |model, queries|
      next queries.all? { looks_up_piece?(it) } if model == RICH_TEXT

      model.include?(PubliclyShown) && (model.edge_code == EdgeTags::SITE || tags.include?("t-#{model.edge_code}-list") || queries.all? { looks_up?(model, it) })
    }.keys
  end

  # A record that was looked up brings its own tag, and one that was not found has none. The tags of a
  # piece are those of its owner, so its owner is enough to find it.
  def looks_up?(model, query) = finds_one?(model, query) || (!model.edge_code && looks_up_piece?(query))

  def looks_up_piece?(query) = query.sql.match?(/ WHERE .*"(\w+_)?id" (=|IN)/)

  def finds_one?(model, query)
    table = Regexp.escape(model.quoted_table_name)
    query.rows? && query.sql.match?(/\ASELECT #{table}\.\* FROM #{table} WHERE (#{table}\."id" (= \?|IN \([?, ]+\))|.* LIMIT 1)\z/) && query.sql.exclude?("ORDER BY")
  end

  # Each model with its queries.
  def reads_of(models = nil)
    Rails.application.eager_load!
    models = (models || ApplicationRecord.descendants.select(&:base_class?) + [RICH_TEXT] - [SamplePost, SamplePiece]).index_by(&:table_name)
    queries = []
    note = ->(event) do
      next if event.payload[:name] == "SCHEMA"

      queries << Query.new(event.payload[:sql].sub("LIMIT ?") { "LIMIT #{event.payload[:binds].last.value}" }, event.payload[:row_count].to_i)
    end
    ActiveSupport::Notifications.subscribed(note, "sql.active_record") { yield }
    queries.flat_map { |query| query.sql.scan(/\b(?:FROM|JOIN)\s+"?(\w+)/i).flatten.map { [models.fetch(it), query] } }
      .group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
  end
end
