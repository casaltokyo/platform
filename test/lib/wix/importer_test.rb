require "test_helper"
require_relative "../../support/old_site"

class Wix::ImporterTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include OldSite

  ADDRESSES = {"addresses.tsv" => "/single-post/una\t/blog/una\n/ja/single-post/hitotsu\t/blog/una\n/event-details/sopar\t/activitats/sopar-2021\n"}

  setup { ImportedRecord.delete_all }

  test "a post comes with its text, its date and its writer, and is public at the address of the list" do
    counts = import posts: [old_post("una", "Una sortida", paragraph("Vam pujar"), memberId: "w1")], files: {**ADDRESSES, "authors.tsv" => "w1\tAnna Prova\n"}
    post = here("una").record

    assert_equal ["Una sortida", "/blog/una", "Anna Prova", Time.utc(2021, 5, 2, 1)], [post.name, post.path, post.author, post.published_at]
    assert_equal "Una sortida Vam pujar", post.live_edition("ca").words
    assert post.visible?
    assert_equal post, Address.leading_from("/single-post/una").owner
    assert_equal({posts: 1, events: 0, new: 1}, counts.slice(:posts, :events, :new))
    assert_nil here("una").notes
  end

  test "two languages of one post are one post, by the list or because the old site says so" do
    import posts: [old_post("hitotsu", "遠足", language: "ja"), old_post("una", "Una"), old_post("futatsu", "二", language: "ja", translationId: "t"), old_post("dues", "Dues", translationId: "t"), old_post("tres", "Tres", translationId: "x")], files: ADDRESSES

    [%w[una hitotsu], %w[dues futatsu]].each do |catalan, japanese|
      post = here(catalan).record
      assert_equal post, here(japanese).record
      assert_equal %w[ca ja], post.live_editions.map(&:language).sort
      assert_equal [false, true], %w[ca ja].map { post.live_edition(it).translation? }
      assert_not post.live_edition("ja").outdated?
      assert_equal post, Address.leading_from("/ja/single-post/#{japanese}").owner
    end
    assert_not_equal here("dues").record, here("tres").record
  end

  test "a translation goes with its pair also when only one of the two is in the list" do
    import posts: [old_post("nova", "新", language: "ja", translationId: "t"), old_post("una", "Una", translationId: "t")], files: ADDRESSES

    assert_equal [here("una").record] * 2, [here("nova").record, Address.leading_from("/blog/una").owner]
  end

  test "a post that nobody has given an address gets one from its title, and its old one leads there" do
    import posts: [old_post("nova", "Una tarda de jocs", path: "/single-post/Tarda-de-jocs")]

    assert_equal "/blog/una-tarda-de-jocs", here("nova").record.path
    assert_equal here("nova").record, Address.leading_from("/single-post/tarda-de-jocs").owner
  end

  test "the demonstration posts of the old site stay there" do
    demo = "/single-post/hashtag-your-posts"
    assert_equal "/blog", LegacyAddresses.new.new_path(demo)

    counts = assert_difference(-> { Post.count }, 1) { import posts: [old_post("demo", "Hashtag", path: demo), old_post("una", "Una")] }
    assert_equal [2, 1, 1], counts.values_at(:posts, :left_out_other_page, :new)
    assert_not ImportedRecord.exists?(outside_id: "demo")
  end

  test "the newest of two posts at one address has it, and the other gets its own" do
    list = {"addresses.tsv" => "/single-post/festa\t/blog/festa-2026\n/single-post/festa2026\t/blog/festa-2026\n"}
    import posts: [old_post("vella", "Festa", path: "/single-post/festa", date: "2017-04-23T01:00:00Z"), old_post("nova", "Festa 2026", path: "/single-post/festa2026", date: "2026-04-07T01:00:00Z")], files: list

    assert_equal %w[/blog/festa /blog/festa-2026], %w[vella nova].map { here(it).record.path }
    assert_equal here("nova").record, Address.leading_from("/single-post/festa").owner
  end

  test "a page that is at the address already keeps it, and a person is told" do
    posts(:calcotada).move_to "/blog/una"
    import posts: [old_post("una", "Una sortida")], files: ADDRESSES

    assert_equal ["/blog/una-sortida", "/blog/una"], [here("una").record.path, posts(:calcotada).reload.path]
    assert_equal [%w[address_taken /blog/una]], reasons("una")
  end

  test "an activity that is over is only something to read, with its place and the short text above the long one" do
    place = {name: "Sala Prova", type: "VENUE", address: {formattedAddress: "東京都千代田区1-1"}}
    import events: [old_event("sopar", "Sopar", paragraph("Un sopar llarg"), location: place, shortDescription: "Vine!"), old_event("altre", "Altre", location: place, price: "0", shortDescription: "Un sopar"), old_event("res", "Res", registration: {type: "NONE"})], files: ADDRESSES
    activity = here("sopar").record

    assert_equal ["/activitats/sopar-2021", "paid", "recap", Time.utc(2021, 12, 4, 9), Time.utc(2021, 12, 4, 12)], [activity.path, activity.kind_name, activity.phase, activity.starts_at, activity.ends_at]
    assert activity.visible?
    assert_equal ["Sala Prova", "東京都千代田区1-1"], [activity.venue.name_ca, activity.venue.address]
    assert_equal "<p>Vine!</p><p>Un sopar llarg</p>", activity.live_edition("ca").blocks.sole.body.body.to_html
    assert_equal ["free", activity.venue, true], here("altre").record.then { [it.kind_name, it.venue, it.takes_sign_ups?] }
    assert_equal "<p>Un sopar</p>", here("altre").record.live_edition("ca").blocks.sole.body.body.to_html
    assert_not here("res").record.takes_sign_ups?
  end

  test "an activity of the past asks for no payment, and nothing leaves: no mail, no work of any part, and one purge for everything" do
    works = Rails.root.glob("app/models/**/*.rb").filter_map { it.relative_path_from(Rails.root.join("app/models")).to_s.delete_suffix(".rb").delete_prefix("concerns/").camelize.constantize }.select { it.is_a?(Class) && it < ApplicationRecord && it.include?(Claimable) }
    assert_includes works, Photo
    EdgePurge.delete_all
    clear_enqueued_jobs

    assert_no_difference(-> { works.sum(&:count) }) { import posts: [old_post("una", "Una")], events: [old_event("sopar", "Sopar"), old_event("altre", "Altre")], files: ADDRESSES }

    assert_equal [EdgeTags::SITE], EdgePurge.pluck(:tag)
    assert_equal %w[EdgePurgeJob], enqueued_jobs.pluck("job_class")
    assert_equal [:posts, :events], Fake::WixGateway.sent.pluck(:call)
    (Fake::Recorder.fakes - [Fake::WixGateway]).each { assert_empty it.sent, it }
    here("sopar").record.then { assert_equal [nil, true, false], [it.sign_up_state, it.rates.empty?, it.next_phases.any?] }
  end

  test "an activity to come says its date and takes nobody, and a cancelled one says so" do
    import events: [old_event("caminada", "Caminada", status: "UPCOMING", starts: "2126-01-09T04:00:00Z", ends: "2126-01-09T07:00:00Z"), old_event("anul", "Anul·lada", status: "CANCELED")]

    assert_equal ["save_the_date", :not_announced], here("caminada").record.then { [it.phase, it.sign_up_state] }
    assert_equal [true, true, "save_the_date"], here("anul").record.then { [it.cancelled?, it.visible?, it.phase] }
  end

  test "the copy of an activity and what is no activity stay there, and a copy in Japanese is its text in Japanese" do
    list = {"addresses.tsv" => %w[concert-vell concert concert-jpn].map { "/event-details/#{it}\t/activitats/concert-2024\n" }.join + "/event-details/plantilla\t/activitats\n/event-details/classes\t/classes-de-catala\n"}
    events = [old_event("concert-vell", "Concert", status: "CANCELED"), old_event("concert", "Concert"), old_event("concert-jpn", "コンサート", paragraph("コンサートです。MIBU")), old_event("plantilla", "Plantilla"), old_event("classes", "Classes")]
    2.times { @counts = import(events:, files: list) }

    assert_equal [5, 1, 2, 2], @counts.values_at(:events, :left_out_copy, :left_out_other_page, :same)
    assert_equal [here("concert").record] * 2, [here("concert-jpn").record, Address.leading_from("/activitats/concert-2024").owner]
    assert_equal %w[Concert コンサート], %w[ca ja].map { here("concert").record.live_edition(it).title }
    assert_not here("concert").record.cancelled?
  end

  test "a page comes from its file, in the languages that it has" do
    brought photos(:sun), as: "sun~mv2.jpg"
    brought site_files(:programme), as: "ugd/p.pdf"
    page = <<~YAML
      address: /entitat
      title: {ca: Entitat, ja: 団体}
      blocks:
        - {kind: text, body: {ca: "<p>Hola</p>", ja: "<p>はい</p>"}}
        - {kind: columns, count: "2", columns: [[{kind: picture, photo: sun~mv2.jpg}], [{kind: gallery, photos: [sun~mv2.jpg]}]]}
        - {kind: file, file: ugd/p.pdf, label: PDF}
    YAML
    import files: {"pages/entitat.yml" => page, "pages/nomes.yml" => "{address: /nomes, title: {ca: Només}, blocks: []}"}
    record = here("ca /entitat").record

    assert_equal [record, "/entitat"], [here("ja /entitat").record, record.path]
    assert_equal ["Entitat <p>Hola</p>", "団体 <p>はい</p>"], %w[ca ja].map { |language| record.live_edition(language).then { "#{it.title} #{it.blocks.first.body.body.to_html}" } }
    assert_equal [photos(:sun).id] * 2, record.live_edition("ca").blocks.flat_map(&:photo_ids)
    assert_equal site_files(:programme).id, record.live_edition("ca").blocks.last.site_file_id
    assert_equal %w[ca], here("ca /nomes").record.live_editions.map(&:language)
  end

  test "twice changes nothing, and keeps what a person changed in between" do
    everything = {posts: [old_post("una", "Una"), old_post("dues", "Dues")], events: [old_event("sopar", "Sopar")], files: ADDRESSES}
    import(**everything)
    here("una").record.then { edit(it, "La nostra") && it.update!(author: "Bernat Prova") && it.move_to("/blog/nostra") }
    EdgePurge.delete_all

    counts = assert_no_difference(-> { [Post, Activity, Edition, Block, Address, ImportedRecord].sum(&:count) }) do
      assert_no_changes(-> { [Edition, Post, Activity, Address].map { |model| model.order(:id).map(&:attributes) } }) { import(**everything) }
    end
    assert_equal 3, counts[:same]
    assert_equal ["La nostra", "Bernat Prova", "/blog/nostra"], here("una").record.then { [it.name, it.author, it.path] }
  end

  test "a change in the old site waits as a draft, and what is public stays" do
    import posts: [old_post("una", "Una")]
    counts = import posts: [old_post("una", "Una de nova")]
    post = here("una").record

    assert_equal 1, counts[:changed]
    assert_equal ["Una", "Una de nova"], [post.live_edition("ca").title, post.draft_edition("ca").title]

    import posts: [old_post("una", "Encara més nova")]
    assert_equal ["Una", "Encara més nova"], here("una").record.then { [it.live_edition("ca").title, it.draft_edition("ca").title] }
    assert_nil here("una").theirs
  end

  test "a text that arrives later waits for somebody to publish it" do
    import posts: [old_post("una", "Una")]
    import posts: [old_post("una", "Una"), old_post("dues", "Dues")], events: [old_event("sopar", "Sopar")], files: ADDRESSES

    %w[dues sopar].each { |id| assert_equal [%w[draft], false], here(id).record.then { [it.editions.map(&:state), it.visible?] }, id }
    draft = here("sopar").record.draft_edition("ca")
    assert draft.publish(by: members(:anna))
    assert_equal ["/activitats/sopar-2021", true], here("sopar").record.then { [it.path, it.visible?] }
  end

  test "a text that changed in both places keeps ours, and shows both to a member" do
    import posts: [old_post("una", "Una"), old_post("dues", "Dues")]
    edit here("una").record, "La nostra"
    counts = import posts: [old_post("una", "La seva", paragraph("Canviat")), old_post("dues", "Dues")]

    assert_equal [1, 1], counts.values_at(:changed_on_both_sides, :same)
    assert_equal "La nostra", here("una").record.live_edition("ca").title
    assert_nil here("una").record.draft_edition("ca")
    assert_equal ["La seva", "La seva Canviat"], here("una").their_edition.then { [it.title, it.words] }
    assert_equal [here("una")], ImportedRecord.undecided.to_a

    assert_equal 2, import(posts: [old_post("una", "La seva", paragraph("Canviat")), old_post("dues", "Dues")])[:same]
    assert here("una").undecided?
  end

  test "when both places say the same again there is nothing to choose" do
    import posts: [old_post("una", "Una")]
    edit here("una").record, "Nova", "<p>Igual</p>"
    import posts: [old_post("una", "Diferent")]
    assert here("una").undecided?

    counts = import posts: [old_post("una", "Nova", paragraph("Igual"))]
    assert_equal [1, false, true], [counts[:same], here("una").undecided?, here("una").untouched?]
  end

  test "a translation that somebody wrote here is not replaced by the one that arrives" do
    import posts: [old_post("una", "Una")], files: ADDRESSES
    here("una").record.save_draft("ja", seen: nil, by: nil, title: "私たち", blocks: [])
    import posts: [old_post("una", "Una"), old_post("hitotsu", "一", language: "ja")], files: ADDRESSES

    assert_equal ["私たち", "一"], here("hitotsu").then { [it.edition.title, it.their_edition.title] }
  end

  test "what was deleted here does not come back" do
    both = [old_post("una", "Una"), old_post("hitotsu", "一", language: "ja")]
    import posts: both, events: [old_event("sopar", "Sopar")], files: ADDRESSES
    here("una").record.destroy!
    here("sopar").record.destroy!

    counts = assert_no_difference(-> { Post.count + Activity.count }) { import posts: both.map { it.merge("title" => "Canviat") }, events: [old_event("sopar", "Sopar")], files: ADDRESSES }
    assert_equal 3, counts[:deleted_here]
  end

  test "a photo that was deleted here stays away from the texts that arrive" do
    brought photos(:hill), as: "hill.jpg"
    brought photos(:sun), as: "sun.jpg"
    photos(:hill).destroy!
    import posts: [old_post("una", "Una", picture("hill.jpg"), picture("sun.jpg"))]

    assert_equal [photos(:sun)], here("una").record.live_edition("ca").blocks.flat_map(&:photos)
  end

  test "the photo of the cover comes too, and what is no photo is told" do
    brought photos(:sun), as: "sun.jpg"
    cover = ->(image, **more) { {media: {wixMedia: image ? {image:} : {videoV2: {id: "x"}}, displayed: true, **more}} }
    import posts: [old_post("a", "A", **cover[{id: "sun.jpg"}]), old_post("b", "B", **cover["wix:image://v1/sun.jpg/sol.jpg#originWidth=1"]), old_post("c", "C", **cover[nil]), old_post("d", "D", **cover[{id: "x"}, displayed: false]), old_post("e", "E")],
      events: [old_event("f", "F", mainImage: {id: "sun.jpg"})]

    assert_equal [photos(:sun), photos(:sun), nil, nil, nil, photos(:sun)], %w[a b c d e f].map { here(it).record.poster }
    assert_equal [[], [], [%w[cover_not_a_picture C]], [], []], %w[a b c d e].map { reasons it }
    assert_stops("G: lost.jpg was not brought") { import posts: [old_post("g", "G", **cover[{id: "lost.jpg"}])] }
  end

  test "another date in the old site is told and changes nothing here" do
    import events: [old_event("sopar", "Sopar")]
    2.times { import events: [old_event("sopar", "Sopar", ends: "2021-12-04T13:00:00Z")] }

    assert_equal Time.utc(2021, 12, 4, 12), here("sopar").record.ends_at
    assert_equal [%w[settings_changed Sopar]], reasons("sopar")

    import events: [old_event("sopar", "Sopar nou", ends: "2021-12-04T13:00:00Z")]
    assert_equal [%w[settings_changed Sopar]], reasons("sopar")
  end

  test "what a person has to look at stays with the text" do
    import posts: [old_post("una", "Una", paragraph(words("mapa", link("地図：http:"))), memberId: "w9")]

    assert_equal [%w[link_dropped mapa:\ 地図：http:], %w[unknown_writer w9]], reasons("una").sort
  end

  test "a count that is not the total of the old site stops everything and says which" do
    Fake::WixGateway.totals = {events: 2}
    assert_stops("The old site has 2 events and gave 1") { import posts: [old_post("una", "Una")], events: [old_event("sopar", "Sopar")] }

    Fake::WixGateway.totals = {}
    assert_stops("The old site has 2 posts and gave 1") { import posts: [old_post("una", "Una")] * 2 }
  end

  test "a text that cannot come stops everything, with its title" do
    good = old_post("una", "Una")
    assert_stops("Estrany: a POLL, which nobody has seen in this site") { import posts: [good, old_post("x", "Estrany", node("POLL"))] }
    assert_stops("Sense fi: ") { import posts: [good], events: [old_event("x", "Sense fi", ends: nil)] }
    assert_stops("Llargg") { import posts: [good, old_post("x", "Llarg" + "g" * 250)] }
  end

  test "the counts say what was there" do
    brought photos(:sun), as: "sun.jpg"
    brought site_files(:programme), as: "p.pdf"
    file = node("FILE", fileData: {name: "PDF", src: {id: "p.pdf"}})
    posts = [old_post("una", "Una", picture("sun.jpg"), gallery("sun.jpg", "sun.jpg"), file)]

    assert_equal [1, 1, 2, 0, 1], import(posts:).values_at(:pictures, :galleries, :gallery_pictures, :videos, :files)
    assert_equal 1, import(posts: [])[:gone_from_there]
  end

  test "a link to the first address of the old site leads to the page of today" do
    post = old_post("una", "Una", paragraph(words("aquí", link("https://example.wixsite.com/casal/single-post/una"))))
    import posts: [post], files: {**ADDRESSES, "first_address.txt" => "example.wixsite.com/casal\n"}

    assert_includes here("una").record.live_edition("ca").blocks.sole.body.body.to_html, %(href="/blog/una")
  end

  test "an import of invented data can go completely" do
    place = {name: "Sala", address: {formattedAddress: "東京都"}}
    import posts: [old_post("una", "Una")], events: [old_event("sopar", "Sopar", location: place)], test_data: true

    rows = ImportedRecord.where(test_data: true)
    assert_equal %w[Activity Post Venue], rows.map(&:record_type).sort
    assert rows.map(&:record).all?(&:test_data)
    rows.where.not(record_type: "Venue").map(&:record).each(&:destroy!)
    assert_equal %w[Venue], ImportedRecord.pluck(:record_type)
  end

  test "a place that was deleted here does not come back with a later activity" do
    place = {name: "Sala", address: {formattedAddress: "東京都"}}
    import events: [old_event("sopar", "Sopar", location: place)]
    here("sopar").record.then { |activity| activity.venue.tap { activity.update! venue: nil }.reload.destroy! }

    import events: [old_event("sopar", "Sopar", location: place), old_event("altre", "Altre", location: place)]
    assert_nil here("altre").record.venue
  end

  private

  def edit(record, title, body = "<p>Nostre</p>")
    record.reload.save_draft("ca", seen: record.newest_edition("ca").mark, by: members(:anna), title:, blocks: [{kind: "text", body:}]).publish(by: members(:anna))
  end

  def reasons(id) = here(id).notes.to_a.map { it.values_at("reason", "detail") }

  def assert_stops(message, &)
    error = assert_no_difference(-> { Post.count + Activity.count + ImportedRecord.count + EdgePurge.count }) { assert_raises(Wix::Importer::Stopped, &) }
    assert_match(/\A#{Regexp.escape message}/, error.message)
  end
end
