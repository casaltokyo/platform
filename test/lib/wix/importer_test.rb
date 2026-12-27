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
    import posts: [old_post("nova", "新", language: "ja", translationId: "t"), old_post("una", "Una sortida", translationId: "t")], files: ADDRESSES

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
    assert_equal [[%w[address_taken /blog/festa-2026]], []], %w[vella nova].map { reasons it }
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
    EdgePurge.delete_all
    clear_enqueued_jobs

    assert_no_difference(-> { works.sum(&:count) }) { import posts: [old_post("una", "Una")], events: [old_event("sopar", "Sopar"), old_event("altre", "Altre"), old_event("caminada", "Caminada", status: "UPCOMING", starts: "2126-01-09T04:00:00Z", ends: "2126-01-09T07:00:00Z")], files: ADDRESSES }

    assert_equal [EdgeTags::SITE], EdgePurge.due.pluck(:tag)
    assert_equal here("caminada").record.then { [it.starts_at, it.ends_at] }, EdgePurge.where.not(id: EdgePurge.due).order(:due_at).pluck(:due_at).uniq
    assert_equal %w[EdgePurgeJob], enqueued_jobs.pluck("job_class").uniq
    assert_equal [false, true, true], enqueued_jobs.map { it[:at].to_f > 1.day.from_now.to_f }.sort_by { it ? 1 : 0 }
    assert_equal [:posts, :events, :files], Fake::WixGateway.sent.pluck(:call)
    assert_nothing_sent
    here("sopar").record.then { assert_equal [nil, true, false], [it.sign_up_state, it.rates.empty?, it.next_phases.any?] }
  end

  test "the calendars of Google are asked for once, however many activities come" do
    GoogleCalendar.ask
    GoogleCalendar.update_all(state: "done", due_at: 1.day.ago)
    once = writes { GoogleCalendar.ask }.grep(/google_calendars/).size
    GoogleCalendar.update_all(state: "done", due_at: 1.day.ago)

    written = writes { import events: %w[una altra tercera].map { old_event(it, it.capitalize) } }

    assert_equal once, written.grep(/google_calendars/).size
    assert_equal %w[board public], GoogleCalendar.pending.pluck(:name).sort
  end

  test "a new place, a page of a file and a second import send nothing either" do
    place = {name: "Sala nova", address: {formattedAddress: "東京都"}}
    page = {"pages/nomes.yml" => "{address: /nomes, title: {ca: Només}, blocks: [{kind: text, body: {ca: <p>Sol</p>}}]}"}
    all = {posts: [old_post("una", "Una")], events: [old_event("sopar", "Sopar", location: place)], files: {**ADDRESSES, **page}}
    changed = {**all, posts: [old_post("una", "Una de nova"), old_post("dues", "Dues")], events: [old_event("sopar", "Sopar llarg", location: place), old_event("altre", "Altre", location: {name: "Una altra", address: {formattedAddress: "大阪府"}})]}

    [all, changed].each do |site|
      EdgePurge.delete_all
      clear_enqueued_jobs
      assert_no_difference(-> { works.sum(&:count) }) { import(**site) }

      assert_equal [EdgeTags::SITE], EdgePurge.pluck(:tag)
      assert_equal %w[EdgePurgeJob], enqueued_jobs.pluck("job_class")
      assert_nothing_sent
    end
    assert_equal ["Sala nova", "Una altra"], %w[sopar altre].map { here(it).record.venue.name_ca }
    assert here("ca /nomes").record.visible?
  end

  test "an activity to come says its date and takes nobody, and a cancelled one says so" do
    import events: [old_event("caminada", "Caminada", status: "UPCOMING", starts: "2126-01-09T04:00:00Z", ends: "2126-01-09T07:00:00Z"), old_event("anul", "Anul·lada", status: "CANCELED")]

    assert_equal ["save_the_date", :not_announced], here("caminada").record.then { [it.phase, it.sign_up_state] }
    assert_equal [true, true, "save_the_date"], here("anul").record.then { [it.cancelled?, it.visible?, it.phase] }
    assert_equal %w[2021-10-01 2021-11-20], here("anul").record.then { [it.announced_at, it.cancelled_at] }.map { it.to_date.iso8601 }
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
    import files: {"pages/entitat.yml" => page, "pages/nomes.yml" => "{address: /nomes, title: {ca: Només}, blocks: [{kind: text, body: {ca: <p>Sol</p>}}]}"}
    record = here("ca /entitat").record

    assert_equal [record, "/entitat"], [here("ja /entitat").record, record.path]
    assert_equal ["Entitat <p>Hola</p>", "団体 <p>はい</p>"], %w[ca ja].map { |language| record.live_edition(language).then { "#{it.title} #{it.blocks.first.body.body.to_html}" } }
    assert_equal [photos(:sun).id] * 2, record.live_edition("ca").blocks.flat_map(&:photo_ids)
    assert_equal site_files(:programme).id, record.live_edition("ca").blocks.last.site_file_id
    assert_equal [["ca", "<p>Sol</p>"]], here("ca /nomes").record.live_editions.map { [it.language, it.blocks.sole.body.body.to_html] }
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

    assert here("sopar").looked_at(digest: here("sopar").notes_digest)
    import events: [old_event("sopar", "Sopar", ends: "2021-12-04T13:00:00Z")]
    assert_nil here("sopar").notes

    import events: [old_event("sopar", "Sopar", ends: "2021-12-04T14:00:00Z")]
    assert_equal [%w[settings_changed Sopar]], reasons("sopar")

    import events: [old_event("sopar", "Sopar nou", ends: "2021-12-04T14:00:00Z")]
    assert_equal [%w[settings_changed Sopar]], reasons("sopar")
  end

  test "an activity that begins to cost something, or to take sign-ups, is told and stays as it is here" do
    free = {registration: {type: "NONE"}}
    asks = {registration: {type: "RSVP"}}
    import events: [old_event("sopar", "Sopar", **free), old_event("taller", "Taller", **asks), old_event("altre", "Altre", **free)]
    import events: [old_event("sopar", "Sopar", **asks), old_event("taller", "Taller"), old_event("altre", "Altre", **free)]

    assert_equal [[%w[settings_changed Sopar]], [%w[settings_changed Taller]], []], %w[sopar taller altre].map { reasons it }
    assert_equal [false, "free"], [here("sopar").record.needs_sign_up, here("taller").record.kind_name]
  end

  test "another date of publication in the old site is told and changes nothing here" do
    import posts: [old_post("una", "Una", date: "2020-01-01T01:00:00Z")]
    import posts: [old_post("una", "Una", date: "2021-01-01T01:00:00Z")]

    assert_equal Time.utc(2020, 1, 1, 1), here("una").record.published_at
    assert_equal [%w[settings_changed Una]], reasons("una")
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

    # One was added at the front between two pages: the last of a page came again, and the new one never did.
    Fake::WixGateway.totals = {posts: 2}
    assert_stops("The old site has 2 posts and gave 2, 1 of them twice") { import posts: %w[una una dues].map { old_post(it, "Una") } }
  end

  test "a text that cannot come stops everything, with its title" do
    good = old_post("una", "Una")
    assert_stops("Estrany: a POLL, which nobody has seen in this site") { import posts: [good, old_post("x", "Estrany", node("POLL"))] }
    assert_stops("Sense fi: ") { import posts: [good], events: [old_event("x", "Sense fi", ends: nil)] }
    assert_stops("Sense etiqueta: ") { import posts: [good], files: {"pages/x.yml" => "{address: /x, title: {ca: Sense etiqueta}, blocks: [{kind: button, label: '', link: /blog}]}"} }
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

  test "a pair has the address of the list also when only the Japanese one has a line" do
    import posts: [old_post("hitotsu", "一", language: "ja", translationId: "t"), old_post("altra", "Una altra", translationId: "t")], files: ADDRESSES

    assert_equal ["/blog/una", here("hitotsu").record], here("altra").record.then { [it.path, it] }
  end

  test "an old address leads here also when the site gives it in code, and when it changes there later" do
    import posts: [old_post("nova", "Nova", path: "/single-post/cal%C3%A7ots")]
    import posts: [old_post("nova", "Nova", path: "/single-post/altra")]

    assert_equal [here("nova").record] * 2, ["/single-post/cal%C3%A7ots", "/single-post/altra"].map { Address.leading_from(it).owner }
  end

  test "of two posts at one address, one goes on when the other is deleted here" do
    list = {"addresses.tsv" => "/single-post/festa\t/blog/festa-2026\n/single-post/festa2026\t/blog/festa-2026\n"}
    old = ->(title) { [old_post("vella", title, path: "/single-post/festa", date: "2017-04-23T01:00:00Z"), old_post("nova", "Festa 2026", path: "/single-post/festa2026", date: "2026-04-07T01:00:00Z")] }
    import posts: old["Festa"], files: list
    here("nova").record.destroy!

    counts = import posts: old["Festa major"], files: list
    assert_equal [1, 1], counts.values_at(:deleted_here, :changed)
    assert_equal "Festa major", here("vella").record.draft_edition("ca").title
  end

  test "of two posts at one address, a translation goes with its own, also when the other is deleted here" do
    list = {"addresses.tsv" => "/single-post/festa\t/blog/festa-2026\n/single-post/festa2026\t/blog/festa-2026\n/ja/single-post/matsuri\t/blog/festa-2026\n"}
    old = [old_post("vella", "Festa", path: "/single-post/festa", date: "2017-04-23T01:00:00Z", translationId: "t"), old_post("nova", "Festa 2026", path: "/single-post/festa2026", date: "2026-04-07T01:00:00Z")]
    translation = old_post("matsuri", "祭", language: "ja", translationId: "t")
    ApplicationRecord.transaction do
      import posts: [*old, translation], files: list
      assert_equal [here("vella").record, "/blog/festa-2026"], [here("matsuri").record, here("nova").record.path]
      raise ActiveRecord::Rollback
    end

    import posts: old, files: list
    here("nova").record.destroy!
    counts = import posts: [*old, translation], files: list
    assert_equal here("vella").record, here("matsuri").record
    assert_equal 1, counts[:deleted_here]
  end

  test "of two posts at one address, each keeps its own translation, whichever of them is newer" do
    list = {"addresses.tsv" => %w[/single-post/festa /single-post/festa2026 /ja/single-post/matsuri /ja/single-post/matsuri2026].map { "#{it}\t/blog/festa\n" }.join}
    import files: list, posts: [
      old_post("vella", "Festa", path: "/single-post/festa", date: "2017-04-23T01:00:00Z", translationId: "t"), old_post("matsuri", "祭", language: "ja", date: "2026-05-01T01:00:00Z", translationId: "t"),
      old_post("nova", "Festa 2026", path: "/single-post/festa2026", date: "2026-04-07T01:00:00Z", translationId: "x"), old_post("matsuri2026", "祭り", language: "ja", date: "2026-04-07T01:00:00Z", translationId: "x")
    ]

    assert_equal [here("vella").record, here("nova").record], [here("matsuri").record, here("matsuri2026").record]
    assert_equal "/blog/festa", here("nova").record.path
    assert_not_equal here("vella").record, here("nova").record
  end

  test "a copy that is made after the import does not take the place of the one that is here" do
    list = {"addresses.tsv" => "/event-details/concert\t/activitats/concert\n/event-details/copia\t/activitats/concert\n"}
    import events: [old_event("concert", "Concert")], files: list
    counts = assert_no_difference(-> { Activity.count }) { import events: [old_event("concert", "Concert"), old_event("copia", "Concert nou", createdDate: "2022-01-01T01:00:00Z")], files: list }

    assert_equal [1, 1], counts.values_at(:left_out_copy, :same)
    assert_not ImportedRecord.exists?(outside_id: "copia")
  end

  test "an activity stays in its language when words in the other one are added, and its pair still finds it" do
    list = {"addresses.tsv" => "/event-details/concert\t/activitats/concert\n/event-details/concert-jpn\t/activitats/concert\n"}
    import events: [old_event("concert-jpn", "コンサート", paragraph("コンサート"))], files: list
    import events: [old_event("concert-jpn", "コンサート", paragraph("コンサート"), paragraph("Un concert amb moltes paraules en català")), old_event("concert", "Concert", paragraph("Un concert"))], files: list

    assert_equal ["ja", "ca"], %w[concert-jpn concert].map { here(it).language }
    assert_equal here("concert-jpn").record, here("concert").record
  end

  test "a page of a file follows it, and shows both texts when they changed in both places" do
    brought photos(:sun), as: "sun.jpg"
    page = ->(title) { {"pages/entitat.yml" => "{address: /entitat, title: {ca: #{title}}, blocks: [{kind: columns, count: '2', columns: [[{kind: picture, photo: sun.jpg}], []]}]}"} }
    import files: page["Entitat"]
    assert_equal 1, assert_no_difference(-> { [Page, Edition, Block, ImportedRecord].sum(&:count) }) { import(files: page["Entitat"]) }[:same]

    row = here("ca /entitat")
    edit row.record, "La nostra"
    import files: page["La seva"]
    assert row.reload.take_theirs(by: members(:anna), seen: row.edition.mark, digest: row.text_digest)
    assert_equal ["La seva", [photos(:sun).id]], row.record.reload.draft_edition("ca").then { [it.title, it.blocks.flat_map(&:photo_ids)] }
  end

  test "a translation that arrives after its post was deleted here does not bring it back" do
    import posts: [old_post("una", "Una")], files: ADDRESSES
    here("una").record.destroy!

    counts = assert_no_difference(-> { Post.count }) { import posts: [old_post("una", "Una"), old_post("hitotsu", "一", language: "ja")], files: ADDRESSES }
    assert_equal 2, counts[:deleted_here]
  end

  test "what nobody has looked at yet stays when the words change, unless it was about the words" do
    posts(:calcotada).move_to "/blog/una"
    more = {memberId: "w9", media: {wixMedia: {videoV2: {id: "x"}}, displayed: true}}
    import posts: [old_post("una", "Una", paragraph(words("mapa", link("mapa:"))), **more)], files: ADDRESSES
    assert_equal %w[address_taken cover_not_a_picture link_dropped unknown_writer], reasons("una").map(&:first).sort

    import posts: [old_post("una", "Una de nova", **more)], files: ADDRESSES
    assert_equal %w[address_taken cover_not_a_picture unknown_writer], reasons("una").map(&:first).sort
  end

  test "a title takes no address that the list gives to another text" do
    list = {"addresses.tsv" => "/single-post/festa\t/blog/festa-2026\n/single-post/festa2026\t/blog/festa-2026\n/single-post/altra\t/blog/festa-2018\n"}
    import posts: [old_post("vella", "Festa 2018", path: "/single-post/festa", date: "2017-04-23T01:00:00Z"), old_post("nova", "Festa 2026", path: "/single-post/festa2026", date: "2026-04-07T01:00:00Z"), old_post("altra", "Festa 2018")], files: list

    assert_equal %w[/blog/festa-2018-2 /blog/festa-2026 /blog/festa-2018], %w[vella nova altra].map { here(it).record.path }
    assert_equal here("altra").record, Address.leading_from("/single-post/altra").owner
  end

  test "an activity without a text comes, and a person is told" do
    counts = import events: [old_event("buida", "Buida", description: nil), old_event("curta", "Curta", description: nil, shortDescription: "Vine!"), old_event("sopar", "Sopar")]
    assert_equal [[%w[without_text Buida]], []], %w[buida curta].map { reasons it }
    assert_equal 2, counts[:without_description]

    import events: [old_event("japonesa", "コンサート", description: nil)]
    assert_equal "ja", here("japonesa").language
  end

  test "a page or a file that was deleted here does not come back" do
    brought site_files(:programme), as: "p.pdf"
    site_files(:programme).destroy!
    assert here("p.pdf").deleted?

    page = ->(title) { {"pages/x.yml" => "{address: /x, title: {ca: #{title}, ja: 頁}, blocks: []}"} }
    import files: page["Pàgina"]
    here("ca /x").record.destroy!
    assert_equal 2, assert_no_difference(-> { Page.count }) { import files: page["Una altra"] }[:deleted_here]
  end

  test "a page of two languages with a text in one of them stops" do
    ["title: {ca: X, ja: 頁}, blocks: [{kind: text, body: {ca: <p>Hola</p>}}]", "title: {ca: X}, blocks: [{kind: text, body: {ca: <p>Hola</p>, ja: <p>はい</p>}}]"].each do |page|
      assert_no_difference(-> { Page.count }) { assert_raises(KeyError) { import files: {"pages/x.yml" => "{address: /x, #{page}}"} } }
    end
  end

  test "a page file that does not say its languages, or says one that is not of the site, stops" do
    ["title: X, blocks: []", "title: X, blocks: [{kind: text, body: {ca: <p>Hola</p>}}]", "title: {ca: X, jp: 頁}, blocks: []", "title: {ca: X}, blocks: [{kind: text, body: {ca: <p>Hola</p>, jp: <p>はい</p>}}]"].each do |page|
      assert_no_difference(-> { Page.count }) { assert_raises(ArgumentError, NoMethodError) { import files: {"pages/x.yml" => "{address: /x, #{page}}"} } }
    end
    assert_equal 1, import(files: {"pages/x.yml" => "{address: /x, title: {ca: X, ja: 頁}, blocks: []}"})[:pages]
  end

  test "what is told about our text stays while somebody has to choose" do
    import posts: [old_post("una", "Una", paragraph(words("mapa", link("mapa:"))))]
    edit here("una").record, "La nostra"
    import posts: [old_post("una", "La seva")]

    assert here("una").undecided?
    assert_equal %w[link_dropped], reasons("una").map(&:first)
  end

  test "a post that is saved there again with the same words has not changed" do
    saved = ->(time) { old_post("una", "Una").tap { it["richContent"] = it["richContent"].merge("metadata" => {"updatedTimestamp" => time}) } }
    import posts: [saved["2021-05-02T01:00:00Z"]]

    assert_equal 1, import(posts: [saved["2026-12-01T01:00:00Z"]])[:same]
  end

  test "a text that was taken off the site here waits for a choice when it changes there" do
    import posts: [old_post("una", "Una")]
    here("una").record.then { it.withdraw("ca", seen: it.newest_edition("ca").mark) }

    assert_equal 1, import(posts: [old_post("una", "La seva")])[:changed_on_both_sides]
    assert_equal ["La seva", nil], here("una").then { [it.their_edition.title, it.edition] }
  end

  test "two files with one page stop, also when the page is here already" do
    page = "{address: /x, title: {ca: X}, blocks: []}"
    2.times do
      assert_stops("There is more than one ca /x") { import files: {"pages/a.yml" => page, "pages/b.yml" => page} }
      import files: {"pages/a.yml" => page}
    end
  end

  test "a place that the board has already is the one of the activity" do
    hall = venues(:hall)
    import events: [old_event("sopar", "Sopar", location: {name: hall.name_ca, address: {formattedAddress: hall.address}})]
    assert_equal hall, here("sopar").record.venue
  end

  test "a place without a name has its address for one, and one without an address is counted" do
    counts = import events: [old_event("sopar", "Sopar", location: {address: {formattedAddress: "東京都千代田区1-1"}}), old_event("altre", "Altre", location: {name: "En línia"})]
    assert_equal "東京都千代田区1-1", here("sopar").record.venue.name_ca
    assert_equal [nil, 1], [here("altre").record.venue, counts[:without_place]]
  end

  test "a place that was deleted here does not come back with a later activity" do
    place = {name: "Sala", address: {formattedAddress: "東京都"}}
    import events: [old_event("sopar", "Sopar", location: place)]
    here("sopar").record.then { |activity| activity.venue.tap { activity.update! venue: nil }.reload.destroy! }

    import events: [old_event("sopar", "Sopar", location: place), old_event("altre", "Altre", location: place)]
    assert_nil here("altre").record.venue
  end

  private

  def writes(&)
    [].tap { |seen| ActiveSupport::Notifications.subscribed(->(*, payload) { seen << payload[:sql] if payload[:sql].match?(/\A(INSERT|UPDATE)/) }, "sql.active_record", &) }
  end

  def works
    Rails.root.glob("app/models/**/*.rb").filter_map { it.relative_path_from(Rails.root.join("app/models")).to_s.delete_suffix(".rb").delete_prefix("concerns/").camelize.constantize }
      .select { it.is_a?(Class) && it < ApplicationRecord && it.include?(Claimable) }.excluding(GoogleCalendar).tap { assert_includes it, Photo }
  end

  def assert_nothing_sent
    fakes = Rails.root.glob("app/gateways/fake/*_gateway.rb").map { "Fake::#{it.basename(".rb").to_s.camelize}".constantize }
    assert_includes fakes, Fake::PostmarkGateway
    (fakes - [Fake::WixGateway]).each { assert_empty it.sent, it }
  end

  def edit(record, title, body = "<p>Nostre</p>")
    record.reload.save_draft("ca", seen: record.newest_edition("ca").mark, by: members(:anna), title:, blocks: [{kind: "text", body:}]).publish(by: members(:anna))
  end

  def reasons(id) = here(id).notes.to_a.map { it.values_at("reason", "detail") }

  def assert_stops(message, &)
    error = assert_no_difference(-> { Post.count + Activity.count + ImportedRecord.count + EdgePurge.count }) { assert_raises(Wix::Importer::Stopped, &) }
    assert_match(/\A#{Regexp.escape message}/, error.message)
  end
end
