require "test_helper"
require_relative "../../support/old_site"
require_relative "../../support/sample_photos"

class Wix::MediaTest < ActiveSupport::TestCase
  include SamplePhotos
  include OldSite

  FILM = "\0\0\0\x18ftypisom\0\0\0\0isom".b

  setup { ImportedRecord.delete_all }

  test "a picture inside a text shows at once, from the only copy of its file, which stays when the photo goes" do
    bring_all posts: [old_post("una", "Una", picture("a.jpg"))], originals: pictures("a.jpg", "b.jpg")
    photo = blocks_of("una").sole.photos.sole
    archived = ArchivedFile.find_by!(outside_id: "a.jpg")

    assert_equal [archived.file.blob, 1200, "Web antiga, 2021"], [photo.original.blob, photo.width, photo.album.name]
    assert photo.ready?
    assert_not ImportedRecord.exists?(outside_id: "b.jpg")

    perform_enqueued_jobs { photo.destroy! }
    assert_equal Fake::WixGateway.originals["a.jpg"], archived.reload.file.download
  end

  test "a gallery that nobody has looked through has nothing public, and the text leaves it out until somebody has" do
    bring_all posts: [old_post("una", "Una", paragraph("Hola"), gallery("a.jpg", "b.jpg"))], originals: pictures("a.jpg", "b.jpg")
    album = Photo.find(ours("a.jpg")).album

    assert_equal ["Una", 2], [album.name, album.photos.held.count]
    assert_empty public_files
    assert_empty Photo.choosable.where(album:)
    assert_equal [["text", []], ["gallery", []]], blocks_of("una").map { [it.kind, it.photos.to_a] }
    assert blocks_of("una").last.nothing_to_show?

    perform_enqueued_jobs { album.look_through shown: album.photo_ids, refused: [ours("b.jpg")] }

    assert_equal [ours("a.jpg")], blocks_of("una").last.photos.map(&:id)
    assert_equal keys_of(Photo.find(ours("a.jpg"))).sort, public_files.sort
    assert_not blocks_of("una").last.nothing_to_show?
  end

  test "a picture that is in a gallery and also inside a text waits" do
    bring_all posts: [old_post("una", "Una", picture("a.jpg")), old_post("dues", "Dues", gallery("a.jpg"))], originals: pictures("a.jpg")

    assert Photo.find(ours("a.jpg")).held_at
  end

  test "photos that a later import adds to a gallery wait, and those that were approved stay public" do
    originals = pictures("a.jpg", "b.jpg", "c.jpg", "d.jpg")
    bring_all posts: [old_post("una", "Una", gallery("a.jpg", "b.jpg"))], originals: originals.first(2).to_h
    album = Photo.find(ours("a.jpg")).album
    perform_enqueued_jobs { album.look_through shown: album.photo_ids, refused: [] }

    bring_all posts: [old_post("una", "Una", gallery("a.jpg", "b.jpg", "c.jpg", "d.jpg"))], originals: originals
    here("una").record.draft_edition("ca").publish by: members(:anna)

    assert_equal [ours("a.jpg"), ours("b.jpg")], blocks_of("una").sole.photos.map(&:id)
    assert_equal [ours("c.jpg"), ours("d.jpg")].sort, album.photos.held.ids.sort
  end

  test "a picture that a later import brings waits for a member too, also the one of a cover" do
    bring_all posts: [old_post("una", "Una")]
    cover = {media: {wixMedia: {image: {id: "b.jpg"}}, displayed: true}}
    bring_all posts: [old_post("una", "Una"), old_post("dues", "Dues", picture("a.jpg"), **cover)], originals: pictures("a.jpg", "b.jpg")

    assert_equal [ours("a.jpg"), ours("b.jpg")].sort, Photo.held.where(id: [ours("a.jpg"), ours("b.jpg")]).ids.sort
    assert_equal ours("b.jpg"), here("dues").record.poster_id
  end

  test "an editor who saves a text before anybody looked at its photos does not lose them" do
    bring_all posts: [old_post("una", "Una", gallery("a.jpg"))], originals: pictures("a.jpg")
    helper = ApplicationController.helpers
    form = ActionView::Helpers::FormBuilder.new("block", blocks_of("una").sole, helper, {})

    assert_includes ApplicationController.render(inline: "<%= photo_picker form, :photo_ids, label: 'Fotos' %>", locals: {form:}), "value=\"#{ours("a.jpg")}\""
  end

  test "a photo that was deleted here does not come back, and neither does its album" do
    site = {posts: [old_post("una", "Una", gallery("a.jpg", "b.jpg")), old_post("dues", "Dues", picture("c.jpg"))], originals: pictures("a.jpg", "b.jpg", "c.jpg")}
    bring_all(**site)
    Photo.find(ours("a.jpg")).destroy!
    Photo.find(ours("c.jpg")).album.destroy!

    assert_no_difference(-> { Photo.count + Album.count }) { bring_all(**site) }
    changed = {**site, posts: [old_post("una", "Una nova", gallery("a.jpg", "b.jpg")), old_post("dues", "Dues noves", picture("c.jpg"))]}
    assert_no_difference(-> { Photo.count + Album.count }) { bring_all(**changed) }
    assert_equal [true, nil], ImportedRecord.where(outside_id: %w[a.jpg b.jpg]).order(:outside_id).map { it.deleted_at&.present? }
  end

  test "a text that was deleted here brings no photos" do
    bring_all posts: [old_post("una", "Una")]
    here("una").record.destroy!

    assert_no_difference(-> { Photo.count }) { bring_all posts: [old_post("una", "Una", gallery("a.jpg"))], originals: pictures("a.jpg") }
  end

  test "an album has the name in Catalan, whichever text comes first" do
    bring_all posts: [old_post("hitotsu", "遠足", gallery("a.jpg"), language: "ja", translationId: "t"), old_post("una", "Una sortida", gallery("a.jpg"), translationId: "t")], originals: pictures("a.jpg")

    assert_equal "Una sortida", Photo.find(ours("a.jpg")).album.name
  end

  test "an import that dies while it writes a preview leaves no photo without one" do
    site = {posts: [old_post("una", "Una", gallery("a.jpg"))], originals: pictures("a.jpg")}
    written = 0
    dying = Module.new { define_method(:upload) { |*all, **more| ((written += 1) == 2) ? raise(Interrupt) : super(*all, **more) } }
    ActiveStorage::Blob.service.singleton_class.prepend dying
    assert_raises(Interrupt) { import(**site) }
    dying.remove_method :upload
    assert_not ImportedRecord.exists?(outside_id: "a.jpg")

    bring_all(**site)
    assert_equal 1, Photo.where(id: ours("a.jpg")).count
    assert_predicate Photo.find(ours("a.jpg")).preview.download, :present?
  end

  test "a picture that was uploaded twice there is one photo, which waits in both places and goes from both" do
    bring_all posts: [old_post("una", "Una", gallery("a.jpg", "b.jpg")), old_post("dues", "Dues", picture("again.jpg"))], originals: twice("a.jpg", "b.jpg")
    photo = Photo.find(ours("a.jpg"))
    assert_equal [photo.id, true], [ours("again.jpg"), photo.held_at?]

    perform_enqueued_jobs { photo.album.look_through shown: photo.album.photo_ids, refused: [photo.id] }
    assert_equal [true, false, true], %w[a.jpg b.jpg again.jpg].map { here(it).deleted? }
    assert_equal keys_of(Photo.find(ours("b.jpg"))).sort, public_files.sort
  end

  test "a picture that a member refused does not come back as its copy" do
    una = old_post("una", "Una", gallery("a.jpg", "b.jpg"))
    bring_all posts: [una], originals: twice("a.jpg", "b.jpg")
    album = Photo.find(ours("a.jpg")).album
    perform_enqueued_jobs { album.look_through shown: album.photo_ids, refused: [ours("a.jpg")] }

    assert_no_difference(-> { Photo.count }) { bring_all posts: [una, old_post("dues", "Dues", picture("again.jpg"))], originals: twice("a.jpg", "b.jpg") }
    assert_predicate here("again.jpg"), :deleted?
  end

  test "a refused picture goes also where a member had uploaded it" do
    own = ready_photo(in_file("own.jpg") { File.binwrite it, Fake::WixGateway.drawn("a.jpg") })
    bring_all posts: [old_post("una", "Una", gallery("a.jpg"))], originals: pictures("a.jpg")
    album = Photo.find(ours("a.jpg")).album
    perform_enqueued_jobs { album.look_through shown: album.photo_ids, refused: [ours("a.jpg")] }

    assert_not Photo.exists?(own.id)
  end

  test "a new picture for a deleted album makes it again" do
    bring_all posts: [old_post("una", "Una", picture("a.jpg"))], originals: pictures("a.jpg")
    Photo.find(ours("a.jpg")).album.destroy!
    2.times { bring_all posts: [old_post("una", "Una", picture("a.jpg")), old_post("dues", "Dues", picture("b.jpg")), old_post("tres", "Tres", picture("c.jpg"))], originals: pictures("a.jpg", "b.jpg", "c.jpg") }

    albums = %w[b.jpg c.jpg].map { Photo.find(ours(it)).album }.uniq
    assert_equal ["Web antiga, 2021"], albums.map(&:name)
    assert_not ImportedRecord.find_by!(record: albums.sole).deleted?
  end

  test "a picture and a file of a page come, and they show at once" do
    page = {"pages/p.yml" => "{address: /entitat, title: {ca: Entitat}, blocks: [{kind: columns, count: '2', columns: [[{kind: picture, photo: a.jpg}], []]}, {kind: file, file: ugd/p.pdf, label: PDF}]}"}
    bring_all files: page, originals: {**pictures("a.jpg"), "p.pdf" => "%PDF-1.4\n%%EOF\n"}
    blocks = here("ca /entitat").record.live_edition("ca").blocks

    assert_equal [ours("a.jpg"), ours("p.pdf")], [blocks.flat_map(&:photos).sole.id, blocks.last.site_file_id]
    assert_equal "Web antiga, pàgines", Photo.find(ours("a.jpg")).album.name
  end

  test "a text that is left out brings no photos" do
    demo = old_post("demo", "Hashtag", picture("a.jpg"), path: "/single-post/hashtag-your-posts")
    assert_no_difference(-> { Photo.count }) { bring_all posts: [demo], originals: pictures("a.jpg") }
  end

  test "the pictures of a gallery are named in either way that the site may have, and what is no picture stops" do
    page = {"pages/p.yml" => "{address: /fotos-prova, title: {ca: Fotos}, blocks: [{kind: gallery, layout: whole, gallery: g1}]}"}
    bring_all files: page, galleries: {"g1" => [{"image" => {"imageInfo" => "wix:image://v1/a.jpg/sol.jpg#originWidth=1"}}]}, originals: pictures("a.jpg")
    assert_equal [ours("a.jpg")], here("ca /fotos-prova").record.live_edition("ca").blocks.sole.photo_ids

    error = assert_raises(Wix::Importer::Stopped) { import files: page, galleries: {"g1" => [{"video" => {}}]} }
    assert_match(/g1 has something that is not a picture/, error.message)

    error = assert_raises(Wix::Importer::Stopped) { import files: page, galleries: {"g1" => [{"image" => {"imageInfo" => "https://example.com/a.jpg"}}]} }
    assert_equal "The gallery g1 names a picture in a way that nobody has seen: https://example.com/a.jpg", error.message
  end

  test "a second import asks for no original and makes no second photo" do
    file = node("FILE", fileData: {name: "Programa", src: {id: "ugd/p.pdf"}})
    site = {posts: [old_post("una", "Una", gallery("a.jpg"), picture("b.jpg"), file)], originals: {**pictures("a.jpg", "b.jpg"), "p.pdf" => "%PDF-1.4\n%%EOF\n"}}
    bring_all(**site)
    Fake::WixGateway.sent.clear

    assert_no_difference(-> { [Photo, Album, SiteFile, ArchivedFile, ActiveStorage::Blob].sum(&:count) }) { bring_all(**site) }
    assert_not_includes Fake::WixGateway.sent.pluck(:call), :original
  end

  test "an import whose texts stop keeps the photos, and the next one uses them" do
    originals = pictures("a.jpg", "b.jpg")
    assert_no_difference(-> { EdgePurge.count }) do
      assert_raises(Wix::Importer::Stopped) { import posts: [old_post("una", "Una", gallery("a.jpg")), old_post("dues", "Dues", node("POLL"))], originals: }
    end
    photo = ours("a.jpg")
    assert_not ImportedRecord.exists?(outside_id: "una")

    bring_all posts: [old_post("una", "Una", gallery("a.jpg"), picture("b.jpg"))], originals: originals
    assert_equal [photo, ours("b.jpg")], blocks_of("una").flat_map(&:photo_ids)
    assert_not Photo.find(ours("b.jpg")).held_at
  end

  test "the gallery of a page goes into the album that its file names, and a gallery with another number of pictures stops" do
    page = {"pages/fotos.yml" => "{address: /fotos-prova, title: {ca: Fotos, ja: 写真}, blocks: [{kind: columns, count: '2', columns: [[{kind: gallery, layout: whole, album: Festa 2024, gallery: g1}], []]}]}"}
    site = {files: page, galleries: {"g1" => %w[a.jpg b.jpg]}, originals: pictures("a.jpg", "b.jpg")}
    Fake::WixGateway.totals = {gallery: 3}
    assert_match(/The gallery g1 has 3 pictures and gave 2/, assert_raises(Wix::Importer::Stopped) { import(**site) }.message)

    Fake::WixGateway.totals = {}
    bring_all(**site)
    assert_equal [[ours("a.jpg"), ours("b.jpg")]] * 2, %w[ca ja].map { here("#{it} /fotos-prova").record.live_edition(it).blocks.last.photo_ids }
    assert_equal ["Festa 2024", 2], Photo.find(ours("a.jpg")).album.then { [it.name, it.photos.held.count] }
  end

  test "only the videos and files of a text are public, and the others stay in the archive" do
    video = node("VIDEO", videoData: {video: {src: {id: "video/film/720p/mp4/file.mp4"}}})
    file = node("FILE", fileData: {name: "Programa", src: {id: "p.pdf"}})
    assert_difference(-> { SiteFile.count }, 2) { bring_all posts: [old_post("una", "Una", video, file)], originals: {"film" => FILM, "other" => FILM, "p.pdf" => "%PDF-1.4\n%%EOF\n"} }

    assert_equal [ours("film"), ours("p.pdf")], blocks_of("una").map(&:site_file_id)
    assert_equal ["Foto film.mp4", FILM], SiteFile.find(ours("film")).then { [it.name, it.file.download] }
    assert_equal SiteFile.where(id: [ours("film"), ours("p.pdf")]).pluck(:key).sort, public_files.sort
    assert_equal 3, ArchivedFile.count
  end

  test "what the site cannot take stops with the way out, and the one of the folder is used instead" do
    video = node("VIDEO", videoData: {video: {src: {id: "video/film/720p/mp4/file.mp4"}}})
    site = {posts: [old_post("una", "Una", video, picture("a~mv2.gif"))], originals: {"film" => "\x1A\x45\xDF\xA3".b, "a~mv2.gif" => "GIF89a"}}
    assert_match(%r{\AUna: a~mv2.gif cannot be used\. .*files/a~mv2 with}, assert_raises(Wix::Importer::Stopped) { import(**site) }.message)

    smaller = {"files/a~mv2.jpg" => Fake::WixGateway.drawn("a")}
    assert_match(%r{\AUna: film cannot be used\. .*files/film with}, assert_raises(Wix::Importer::Stopped) { import(**site, files: smaller) }.message)

    bring_all(**site, files: {**smaller, "files/film.mp4" => FILM})
    assert_equal [ours("film"), [ours("a~mv2.gif")]], blocks_of("una").then { [it.first.site_file_id, it.last.photo_ids] }
    assert_equal ["GIF89a", FILM], [ArchivedFile.find_by!(outside_id: "a~mv2.gif").file.download, SiteFile.find(ours("film")).file.download]
  end

  test "a picture of a gallery that is cut short stops with its name" do
    whole = Vips::Image.gaussnoise(600, 400).cast(:uchar).then { {"a.jpg" => it.jpegsave_buffer, "b.png" => it.pngsave_buffer} }
    site = {posts: [old_post("una", "Una", gallery("a.jpg", "b.png"))], originals: whole.transform_values { it.byteslice(0, it.bytesize / 2) }}
    files = whole.transform_keys { "files/#{it}" }

    assert_match(%r{\AUna: a.jpg cannot be used\. .+[^.]\. Put another one in the folder, as files/a with}, assert_raises(Wix::Importer::Stopped) { import(**site) }.message)
    assert_match(/\AUna: b.png cannot be used/, assert_raises(Wix::Importer::Stopped) { import(**site, files: files.slice("files/a.jpg")) }.message)
    bring_all(**site, files:)
    assert_equal [true, true], %w[a.jpg b.png].map { here(it).record.held_at? }
  end

  test "a file that is in no list is asked for, and the one of the folder takes the place of one that nobody has" do
    video = node("VIDEO", videoData: {video: {src: {id: "video/film/720p/mp4/file.mp4"}}})
    site = {posts: [old_post("una", "Una", video, picture("a~mv2.jpg"))]}
    Fake::WixGateway.old_files = []
    bring_all(**site, originals: pictures("a~mv2.jpg"), files: {"files/film.mp4" => FILM})

    assert_equal [{kind: "IMAGE", id: "a~mv2.jpg"}], Fake::WixGateway.sent.select { it[:call] == :original }.map { it.slice(:kind, :id) }
    assert_equal %w[a~mv2.jpg], ArchivedFile.pluck(:outside_id)
    assert_equal [ours("film"), [ours("a~mv2.jpg")]], blocks_of("una").then { [it.first.site_file_id, it.last.photo_ids] }
  end

  test "each file that is in no list is asked for as what its text says that it is, and once" do
    video = node("VIDEO", videoData: {video: {src: {id: "video/film/720p/mp4/file.mp4"}}})
    file = node("FILE", fileData: {name: "Programa", src: {id: "ugd/p.pdf"}})
    page = {"pages/p.yml" => "{address: /x, title: {ca: X}, blocks: [{kind: picture, photo: old.png}, {kind: video, file: curt}, {kind: file, file: q.pdf, label: PDF}]}"}
    documents = {"p.pdf" => "%PDF-1.4\n%%EOF\n", "q.pdf" => "%PDF-1.4\n1\n%%EOF\n"}
    site = {posts: [old_post("una", "Una", video, picture("old.jpg"), file)], files: page, originals: {**pictures("old.jpg", "old.png"), "film" => FILM, "curt" => "#{FILM} ", **documents}}
    Fake::WixGateway.old_files = []
    bring_all(**site)

    asked = Fake::WixGateway.sent.select { it[:call] == :original }
    assert_equal({"old.jpg" => "IMAGE", "old.png" => "IMAGE", "film" => "VIDEO", "curt" => "VIDEO", "p.pdf" => "DOCUMENT", "q.pdf" => "DOCUMENT"}, asked.to_h { it.values_at(:id, :kind) })
    assert_equal [0, 0], import(**site).values_at(:originals_copied, :originals_gone_from_there)
  end

  test "a picture that is in the list and does not come stops its text, which is not published without it" do
    Fake::WixGateway.old_files = [Fake::WixGateway.described("a.jpg", "x")]
    site = {posts: [old_post("una", "Una", picture("a.jpg"))]}
    assert_equal "Una: a.jpg was not brought from the old site", assert_raises(Wix::Importer::Stopped) { import(**site) }.message
    assert_not ImportedRecord.exists?(outside_id: "una")

    bring_all(**site, files: {"files/a.jpg" => Fake::WixGateway.drawn("a")})
    assert_equal [[ours("a.jpg")]], blocks_of("una").map(&:photo_ids)
  end

  test "what the old site has lost is left out of the texts and pages that show it, and a person is told" do
    lost = node("FILE", fileData: {src: {id: "ugd/x_1.pdf"}, name: "Programa.pdf"})
    page = {"pages/x.yml" => "{address: /x, title: {ca: X}, blocks: [{kind: picture, photo: lost.jpg}, {kind: gallery, photos: [lost.jpg]}, {kind: columns, count: '2', columns: [[{kind: gallery, photos: [a.jpg, lost.jpg]}], []]}, {kind: band, colour: grey, photo: lost.jpg, columns: [[{kind: text, body: {ca: <p>Hola</p>}}]]}, {kind: file, file: ugd/x_1.pdf, label: PDF}, {kind: band, title: {ca: Voluntaris}, photo: lost.jpg}]}"}
    posts = [old_post("una", "Una", paragraph("Hola"), picture("lost.jpg", caption("El sopar")), gallery("a.jpg", "lost.jpg"), gallery("lost.jpg"), lost, media: {wixMedia: {image: {id: "lost.jpg"}}}), old_post("dues", "Dues", picture("a.jpg"))]
    counts = nil
    perform_enqueued_jobs { counts = import(posts:, files: page, originals: pictures("a.jpg")) }

    assert_equal 2, counts[:files_that_nobody_has]
    assert_equal %w[text gallery], blocks_of("una").map(&:kind)
    assert_equal [ours("a.jpg")], blocks_of("una").last.photo_ids
    assert_nil here("una").record.poster
    assert_equal [["cover_gone", "Una"], ["files_gone", "4"], ["words_of_picture", "El sopar"], ["words_of_picture", "Programa.pdf"]], here("una").notes.map { it.values_at("reason", "detail") }.sort
    assert_nil here("dues").notes
    assert_equal [%w[band band columns gallery text], [["files_gone", "6"]]], [here("ca /x").record.live_edition("ca").blocks.map(&:kind).sort, here("ca /x").notes.map { it.values_at("reason", "detail") }]

    assert_equal 3, import(posts:, files: page, originals: pictures("a.jpg"))[:same]

    import posts: [old_post("una", "Una", paragraph("Hola de nou"), media: posts.first["media"]), posts.last], files: page, originals: pictures("a.jpg")
    assert_equal [%w[cover_gone Una]], here("una").notes.map { it.values_at("reason", "detail") }
  end

  test "a person is told about a picture that is lost later, or lost no more, when the words stay the same" do
    told = -> { ["una", "ca /x"].map { |id| here(id).notes.to_a.map { it.values_at("reason", "detail") } } }
    page = ->(*blocks) { {"pages/x.yml" => "{address: /x, title: {ca: X}, blocks: [{kind: text, body: {ca: <p>Hola</p>}}, #{blocks.join(", ")}]}"} }
    bring_all posts: [old_post("una", "Una", paragraph("Hola"))], files: page.call
    assert_equal [[], []], told.call

    import posts: [old_post("una", "Una", paragraph("Hola"), picture("lost.jpg", caption("El sopar")))], files: page.call("{kind: picture, photo: lost.jpg}")
    assert_equal [[%w[files_gone 1], ["words_of_picture", "El sopar"]], [%w[files_gone 1]]], told.call

    import posts: [old_post("una", "Una", paragraph("Hola"))], files: page.call
    assert_equal [[], []], told.call
    assert_equal [false, false], ["una", "ca /x"].map { here(it).record.current_editions.any?(&:draft?) }
  end

  test "a lost picture leaves what holds it, and its cover that comes back is no change of the old site" do
    cells = node("LAYOUT", node("LAYOUT_CELL", paragraph("Hola")), node("LAYOUT_CELL", paragraph("Bon dia"), picture("lost.jpg")))
    posts = [old_post("una", "Una", cells, media: {wixMedia: {image: {id: "lost.jpg"}}})]
    events = [old_event("sopar", "Sopar", mainImage: {id: "lost.jpg"})]
    bring_all(posts:, events:)
    assert_equal %w[columns text text], blocks_of("una").map(&:kind).sort
    assert_equal %w[cover_gone files_gone], here("una").notes.pluck("reason").sort
    noted = here("sopar").notes.pluck("reason")
    assert_includes noted, "cover_gone"

    import posts:, events:, files: {"files/lost.jpg" => Fake::WixGateway.drawn("a")}
    assert_equal [%w[cover_gone], noted], %w[una sopar].map { |id| here(id).notes.pluck("reason") }
    # The folder of another day no longer has it, and the platform does.
    assert_equal 2, import(posts:, events:)[:same]
  end

  private

  def bring_all(**) = perform_enqueued_jobs { import(**) }
  def pictures(*ids) = ids.to_h { [it, Fake::WixGateway.drawn(it)] }
  def twice(first, *others) = pictures(first, *others).then { {**it, "again.jpg" => it[first]} }
  def ours(old) = here(old).record_id
  def blocks_of(id) = here(id).record.reload.live_edition("ca").blocks
  def public_files = ActiveStorage::Blob.where(service_name: StoredFile::PUBLIC).pluck(:key)
end
