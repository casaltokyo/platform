require "test_helper"
require "support/old_text"

class Wix::RichContentTest < ActiveSupport::TestCase
  include OldText

  setup do
    @photos = {"sun.jpg" => photos(:sun).id, "hill.jpg" => photos(:hill).id}
    @files = {"film" => site_files(:film).id, "programme.pdf" => site_files(:programme).id}
    @links = Wix::Links.new
  end

  test "words keep what was chosen for them, and not what a paste brought" do
    red = SafeText::HIGHLIGHT
    {[bold] => "<strong>x</strong>", [bold(400)] => "x", [{type: "ITALIC", italicData: true}] => "<em>x</em>", [{type: "ITALIC", italicData: false}] => "x",
     [{type: "UNDERLINE", underlineData: true}] => "<u>x</u>", [{type: "UNDERLINE", underlineData: false}] => "x", [{type: "FONT_SIZE", fontSizeData: {value: 18, unit: "PX"}}] => "x",
     [coloured("#E21C21")] => %(<mark style="#{red}">x</mark>), [coloured("#d59900")] => %(<mark style="#{red}">x</mark>), [coloured("#333333")] => "x",
     [bold, coloured("#E21C21")] => %(<mark style="#{red}"><strong>x</strong></mark>),
     [link("https://example.com/a?b=1&c=2"), {type: "UNDERLINE"}, coloured("#E21C21")] => '<a href="https://example.com/a?b=1&amp;c=2">x</a>'}.each do |decorations, html|
      assert_equal [{kind: "text", body: "<p>#{html}</p>"}], blocks(paragraph(words("x", *decorations))), decorations
    end
  end

  test "words that were cut in pieces are one again, and what looks like HTML is text" do
    assert_equal [text("<p><strong>Bon dia</strong> &lt;b&gt;<br>a tothom</p>")], blocks(paragraph(words("Bon ", bold), words("dia", bold), words(" <b>\na\u200B tothom")))
    url = "https://example.com"
    assert_equal [text(%(<p><a href="#{url}"><strong>a</strong>b</a></p>))], blocks(paragraph(words("a", bold, link(url)), words("b", link(url))))
  end

  test "lines that touched stay together, and an empty one begins a paragraph" do
    assert_equal [text("<p>a<br>b</p><p>c</p>")], blocks(paragraph("a"), paragraph("b"), paragraph, paragraph(" "), paragraph("\u200B"), paragraph("c"))
    assert_empty blocks(paragraph, paragraph(""), paragraph(words(" ", bold)), node("HEADING", words(" ", bold), headingData: {level: 2}))
  end

  test "titles, lists, quotes and lines go into the same text" do
    list = node("BULLETED_LIST", item(paragraph("a")), item(paragraph("b"), paragraph("c")))
    numbers = node("ORDERED_LIST", item(paragraph("d")), orderedListData: {start: "3"})
    nodes = [heading("T", 2), heading("S", 3), heading("R", 5), heading("", 2), list, numbers, node("BLOCKQUOTE", paragraph("q")), node("DIVIDER", dividerData: {})]

    assert_equal [text("<h2>T</h2><h3>S</h3><h3>R</h3><ul><li>a</li><li>b<br>c</li></ul><ol start=\"3\"><li>d</li></ol><blockquote><p>q</p></blockquote><hr>")], blocks(*nodes)
  end

  test "a picture keeps its caption, its link and about its size" do
    whole = {kind: "picture", photo_id: photos(:sun).id, caption: nil, link: nil, size: "wide"}
    assert_equal [whole], blocks(picture("sun.jpg"))
    assert_equal [whole.merge(caption: "El sol", link: "https://example.com")], blocks(picture("sun.jpg", caption("El sol"), link: {url: "https://example.com"}))
    content = content(picture("sun.jpg", caption: "Un altre", link: {url: ""}))
    assert_equal [[whole.merge(caption: "Un altre")], []], [content.blocks, content.notes]
    assert_equal "wide", blocks(node("IMAGE", imageData: {image: {src: {id: "sun.jpg"}}})).sole[:size]
    {{size: "SMALL"} => "medium", {size: "FULL_WIDTH"} => "wide", {custom: "350"} => "medium", {custom: "120"} => "small", {custom: "700"} => "wide"}.each do |width, size|
      assert_equal [size], blocks(picture("sun.jpg", width:)).pluck(:size), width
    end
  end

  test "a gallery keeps the order of its pictures, and does not cut those that were whole" do
    assert_equal [{kind: "gallery", photo_ids: [photos(:hill).id, photos(:sun).id], layout: "squares"}], blocks(gallery("hill.jpg", "sun.jpg"))
    assert_equal %w[whole whole squares], blocks(*%w[COLLAGE MASONRY THUMBNAIL].map { gallery "sun.jpg", layout: it }).pluck(:layout)
  end

  test "a video is a file of ours or the one of another site, and a file keeps its name" do
    ours = node("VIDEO", caption("El castell"), videoData: {video: {src: {id: "video/film/720p/mp4/file.mp4"}}})
    theirs = node("VIDEO", videoData: {video: {src: {url: "https://vimeo.com/123"}}})
    file = node("FILE", fileData: {src: {id: "programme.pdf"}, name: "Programa.pdf", type: "pdf", size: 1000})

    assert_equal [{kind: "video", site_file_id: site_files(:film).id, caption: "El castell"}, {kind: "video", link: "https://vimeo.com/123", caption: nil},
      {kind: "file", site_file_id: site_files(:programme).id, label: "Programa.pdf"}], blocks(ours, theirs, file)
  end

  test "a button keeps about its colour, and one that leads nowhere is words that a person is told of" do
    link = {url: "https://example.com"}
    assert_equal %w[black red yellow], blocks(button("a", link:), button("a", link:, background: "#D91B10"), button("a", link:, background: "#F9B233")).pluck(:colour)
    {{background: {type: "COLOR", color: "#FFDF00"}} => "yellow", {backgroundColor: "#0e0e0e"} => "black", {colors: {}} => "red", {} => "red"}.each do |styles, colour|
      assert_equal [colour], blocks(button("a", link:, styles:)).pluck(:colour), styles
    end

    content = content(*%w[CENTER LEFT RIGHT].map { button(it, link:, containerData: {alignment: it}) }, button("sense", link:))
    assert_equal %w[center left left left], content.blocks.pluck(:place)
    assert_equal [[:alignment, "RIGHT"]], reasons(content)

    content = content(button("Reserves", link: {url: ""}))
    assert_equal [text("<p><strong>Reserves</strong></p>")], content.blocks
    assert_equal [[:button_without_link, "Reserves"]], reasons(content)
  end

  test "columns stay columns, and one alone is no column" do
    assert_equal [{kind: "columns", count: "3", columns: [[text("<p>a</p>")], [text("<p>b</p>"), blocks(picture("sun.jpg")).sole], []]}],
      blocks(node("LAYOUT", cell(paragraph("a")), cell(paragraph("b"), picture("sun.jpg")), cell(paragraph)))
    assert_equal [text("<p>a</p>")], blocks(node("LAYOUT", cell(paragraph("a"))))
  end

  test "a table of words is a table, and one with pictures is columns" do
    assert_equal [text("<figure><table><tbody><tr><td><p>a</p></td><td></td></tr><tr><td><p>b</p></td><td><p>c</p></td></tr></tbody></table></figure>")],
      blocks(node("TABLE", row(paragraph("a"), paragraph), row(paragraph("b"), paragraph("c")), tableData: {}))
    assert_equal [text("<p>a</p><figure><table><tbody><tr><td><p>b</p></td></tr></tbody></table></figure><p>c</p>")], blocks(paragraph("a"), node("TABLE", row(paragraph("b")), tableData: {}), paragraph("c"))
    assert_equal [{kind: "columns", count: "2", columns: [[text("<p>a</p>")], blocks(picture("sun.jpg"))]}], blocks(node("TABLE", row(paragraph("a"), picture("sun.jpg")), tableData: {}))
    assert_equal blocks(node("TABLE", row(paragraph("a"), picture("sun.jpg")), tableData: {})) + blocks(node("TABLE", row(picture("hill.jpg"), paragraph("b")), tableData: {})),
      blocks(node("TABLE", row(paragraph("a"), picture("sun.jpg")), row(picture("hill.jpg"), paragraph("b")), tableData: {}))
  end

  test "what nobody has seen stops, with the name of the text" do
    gallery = gallery("sun.jpg").merge("nodes" => [paragraph("x")])
    video = {videoData: {video: {src: {url: "https://example.com/film"}}}}
    {node("POLL") => "a POLL", node("BLOCKQUOTE", node("BUTTON")) => "a BUTTON among paragraphs", node("GALLERY", galleryData: {items: [{video: {}}]}) => "a gallery with something that is not a picture", paragraph(node("EMOJI")) => "a EMOJI among words", paragraph(words("x", {type: "SPOILER"})) => "words with SPOILER",
     node("BULLETED_LIST", item(node("BULLETED_LIST"))) => "a BULLETED_LIST in a LIST_ITEM", node("BULLETED_LIST", node("DIVIDER")) => "a DIVIDER in a BULLETED_LIST",
     node("LAYOUT", cell, node("BUTTON", buttonData: {text: "x"})) => "a BUTTON in a LAYOUT", node("TABLE", node("BUTTON")) => "a BUTTON in a TABLE", node("TABLE", node("TABLE_ROW", node("BUTTON"))) => "a BUTTON in a TABLE_ROW", node("VIDEO", **video) => "a video of a site", picture("sun.jpg", paragraph("x")) => "a IMAGE with something inside", gallery => "a GALLERY with something inside",
     node("BUTTON", paragraph("x"), buttonData: {text: "x"}) => "a BUTTON with something inside", node("FILE", paragraph("x"), fileData: {src: {id: "x"}}) => "a FILE with something inside",
     node("DIVIDER", paragraph("x")) => "a DIVIDER with something inside", picture(nil) => "without its identifier", node("IMAGE", imageData: {}) => "without its identifier",
     node("FILE", fileData: {name: "x"}) => "without its identifier", node("VIDEO", videoData: {}) => "a video of a site",
     picture("sun.jpg", node("CAPTION", node("EMOJI"))) => "a EMOJI among words", picture("sun.jpg", node("CAPTION", words("x", {type: "SPOILER"}))) => "words with SPOILER",
     node("LAYOUT", *Array.new(5) { cell }) => "5 columns", node("LAYOUT", cell(node("LAYOUT", cell, cell)), cell) => "columns inside others",
     node("LAYOUT", cell(node("TABLE", row(picture("sun.jpg"), paragraph("x")))), cell) => "columns inside others"}.each do |node, reason|
      error = assert_raises(Wix::RichContent::Refused, reason) { blocks(node) }
      assert_match(/\ASant Joan 2024: .*#{reason}/, error.message)
    end
  end

  test "a picture that was not brought stops, with the name of the text" do
    error = assert_raises(Wix::RichContent::Refused) { blocks(gallery("sun.jpg", "lost.jpg")) }
    assert_equal "Sant Joan 2024: lost.jpg was not brought from the old site", error.message

    @photos["empty.jpg"] = nil
    assert_match(/empty.jpg was not brought/, assert_raises(Wix::RichContent::Refused) { blocks(picture("empty.jpg")) }.message)
  end

  test "pictures, galleries, videos and files are counted before and after, also those in columns" do
    nodes = [node("LAYOUT", cell(picture("sun.jpg")), cell(gallery("sun.jpg", "hill.jpg"))), picture("hill.jpg")]
    assert_equal({pictures: 2, galleries: 1, gallery_pictures: 2, videos: 0, files: 0}, content(*nodes).counts)

    losing = content(*nodes)
    losing.define_singleton_method(:gallery) { |node| super(node).merge(photo_ids: []) }
    assert_match(/Sant Joan 2024: had .*gallery_pictures: 2.* and would have .*gallery_pictures: 0/, assert_raises(Wix::RichContent::Refused) { losing.blocks }.message)
  end

  test "a text that would lose words stops, wherever they are" do
    nodes = [paragraph("Un <b>\u200B ", words("dos", bold)), node("LAYOUT", cell(picture("sun.jpg", caption("tres"))), cell(button("quatre", link: {url: "/x"}))), picture("sun.jpg", caption: "cinc"), node("BULLETED_LIST", item(paragraph("sis")))]
    assert_equal 4, content(*nodes).blocks.size

    [[:text, ->(*) { [] }], [:caption, ->(*) {}], [:caption_of_picture, ->(*) {}], [:button, ->(*) { [] }]].each do |piece, nothing|
      losing = content(*nodes)
      losing.define_singleton_method(piece, &nothing)
      assert_equal "Sant Joan 2024: would not keep its words as they are", assert_raises(Wix::RichContent::Refused) { losing.blocks }.message, piece
    end
  end

  test "what lost something small is told, once" do
    centred = paragraph("Al mig", align: "CENTER")
    content = content(centred, paragraph, paragraph(words("aquí", {type: "ANCHOR", anchorData: {anchor: "a"}})), paragraph(words("mapa", link("地図：http:"))), paragraph("i"), paragraph(words("mapa", link("地図：http:"))))

    assert_equal [[:alignment, "Al mig"], [:anchor, "aquí"], [:link_dropped, "mapa: 地図：http:"]], reasons(content)
  end

  test "each text has its own notes, also when they share the list of addresses" do
    one, other = content(paragraph(words("mapa", link("http:")))), content(paragraph("a"))

    assert_equal [[[:link_dropped, "mapa: http:"]], []], [one, other].map { reasons it }
  end

  test "the words that go away with a lost picture are told, also those of one in a gallery" do
    items = [["hill.jpg", "El turó", ""], ["sun.jpg", "El sol", "Un sol"]].map { |id, title, words| {image: {media: {src: {id:}}}, title:, altText: words} }
    text = document(picture("lost.jpg", caption("El sopar"), caption: "La nit", altText: "Una taula", title: "El sopar"), picture("sun.jpg", caption("\u200B"), caption: "El sopar\u200B"), node("GALLERY", galleryData: {items:}))

    assert_equal ["El sopar", "La nit", "Una taula", "Un sol", "El sol"], Wix::RichContent.words_with(Set["lost.jpg", "sun.jpg"], text)
    assert_empty Wix::RichContent.words_with(Set["other.jpg"], text)
  end

  test "the words of a picture that no block can hold are told" do
    image = {image: {src: {id: "sun.jpg"}}, altText: "Un sol"}
    content = content(node("IMAGE", imageData: image), node("GALLERY", galleryData: {items: [{image: {media: {src: {id: "hill.jpg"}}}, title: "El turó", altText: ""}]}))

    assert_equal [[:words_of_picture, "Un sol"], [:words_of_picture, "El turó"]], reasons(content)

    assert_equal [[], [[:words_of_picture, "Un altre"]]], ["El sol", "Un altre"].map { reasons content(picture("sun.jpg", caption("El sol"), caption: it)) }
    assert_equal "Un altre", blocks(picture("sun.jpg", caption("\u200B"), caption: "Un altre")).sole[:caption]
  end

  test "a caption is words, with a space between its paragraphs" do
    captions = [[words("El "), words("sol", bold)], [paragraph("El sol", " baix"), paragraph("de tarda"), words("d'"), words("hivern")], [words("\u200B")]].map { node("CAPTION", *it, captionData: {}) }

    assert_equal ["El sol", "El sol baix de tarda d'hivern", nil], blocks(*captions.map { picture("sun.jpg", it) }).pluck(:caption)
  end

  test "a link that no block can hold is told" do
    content = content(picture("sun.jpg", node("CAPTION", words("El sol, de "), words("la Mercè", link("https://example.com")), captionData: {})), picture("sun.jpg", link: {anchor: "lloc"}),
      node("GALLERY", galleryData: {items: [{image: {media: {src: {id: "hill.jpg"}}, link: {url: "https://example.com/turo"}}}]}))

    assert_equal ["El sol, de la Mercè", nil], content.blocks.first(2).pluck(:caption)
    assert_nil content.blocks.second[:link]
    assert_equal [[:link_left_out, "la Mercè: https://example.com"], [:link_left_out, "lloc"], [:link_left_out, "https://example.com/turo"]], reasons(content)
  end

  test "a link cannot leave its address" do
    assert_equal [text(%(<p><a href="https://example.com/&quot;onclick=&quot;x">aquí</a></p>))], blocks(paragraph(words("aquí", link('https://example.com/"onclick="x'))))
  end

  test "a whole old text is published and looks like one" do
    post = Post.create!(published_at: 1.day.ago)
    post.move_to "/blog/sant-joan-2024"
    content = content(heading("Programa", 2), paragraph(words("Vine", coloured("#E21C21"))), node("LAYOUT", cell(paragraph("Preu")), cell(paragraph("Lloc"))), picture("sun.jpg", caption("El sol")),
      gallery("sun.jpg", "hill.jpg", layout: "MASONRY"), button("Reserves", link: {url: "https://example.com"}, background: "#D91B10"))
    draft = post.save_draft("ca", seen: nil, by: nil, title: "Sant Joan 2024", blocks: content.blocks)
    assert draft.publish(by: nil), draft.errors.full_messages.inspect

    assert_equal %w[text columns picture gallery button], post.reload.live_edition("ca").blocks_in.map(&:kind)
    assert_empty post.live_edition("ca").blocks_in.select(&:nothing_to_show?)
  end

  private

  def content(*nodes) = Wix::RichContent.new(document(*nodes), name: "Sant Joan 2024", photos: @photos, files: @files, links: @links)
  def blocks(*nodes) = content(*nodes).blocks
  def text(body) = {kind: "text", body:}
  def reasons(content) = content.notes.map { [it.reason, it.detail] }
end
