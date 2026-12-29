# Pieces of an invented text of the old site, with the structure that its editor gives them.
module OldText
  private

  def document(*nodes) = {"nodes" => nodes}
  def node(type, *nodes, **data) = {"type" => type, "id" => "x", "nodes" => nodes, **data.deep_stringify_keys}
  def words(text, *decorations) = node("TEXT", textData: {text:, decorations:})
  def paragraph(*pieces, align: "AUTO") = node("PARAGRAPH", *pieces.map { it.is_a?(String) ? words(it) : it }, paragraphData: {textStyle: {textAlignment: align}})
  def heading(text, level) = node("HEADING", words(text), headingData: {level:, textStyle: {textAlignment: "AUTO"}})
  def item(*nodes) = node("LIST_ITEM", *nodes)
  def cell(*nodes) = node("LAYOUT_CELL", *nodes, layoutCellData: {colSpan: 4})
  def row(*cells) = node("TABLE_ROW", *cells.map { node("TABLE_CELL", *Array.wrap(it), tableCellData: {}) })
  def caption(text) = node("CAPTION", words(text), captionData: {})

  def bold(weight = 700) = {type: "BOLD", fontWeightValue: weight}
  def coloured(colour) = {type: "COLOR", colorData: {foreground: colour, background: "transparent"}}
  def link(url) = {type: "LINK", linkData: {link: {url:, target: "BLANK"}}}

  def picture(id, *inside, width: {size: "CONTENT"}, **data) = node("IMAGE", *inside, imageData: {containerData: {width:, alignment: "CENTER"}, image: {src: {id:}, width: 800, height: 600}, **data})
  def button(text, background: "#000000", styles: {colors: {background:}}, **data) = node("BUTTON", buttonData: {text:, type: "LINK", styles:, **data})

  def gallery(*ids, layout: "GRID")
    items = ids.map { {image: {media: {src: {url: "https://static.wixstatic.com/media/#{it}"}, width: 800, height: 600}}} }
    node("GALLERY", galleryData: {items:, options: {layout: {type: layout}}})
  end
end
