# A text of the old site, in the format of its editor, as the blocks of an edition. What it does not know
# is refused with the name of the text, so that nothing is lost in silence.
#
#   content = Wix::RichContent.new(document, name: "Sant Joan 2024", photos:, files:, links: Wix::Links.new)
#   post.save_draft("ca", seen: nil, by: nil, title:, blocks: content.blocks)
#
# photos and files give our identifier for each one of the old site.
class Wix::RichContent
  class Refused < StandardError; end

  NAMED_WIDTHS = {"SMALL" => "medium"}
  UNCROPPED = %w[COLLAGE MASONRY]
  COLUMN_COUNTS = Block::Columns::COUNTS.map(&:to_i)

  def self.media_id(address) = address[%r{(?:\A|/)(?:media|video|ugd)/([^/?]+)}, 1] || address

  # In an address such as wix:image://v1/abc~mv2.jpg/name.jpg.
  def self.id_in(address) = address[%r{\Awix:image://v1/([^/#?]+)}, 1]

  # Every node of a document, in the order of reading.
  def self.nodes_in(node) = node.fetch("nodes", []).flat_map { [it, *nodes_in(it)] }

  def self.plain(node) = nodes_in(node).map { it.dig("textData", "text") }.join

  def self.counts(document)
    nodes = nodes_in(document)
    galleries = nodes.select { it["type"] == "GALLERY" }
    {pictures: nodes.count { it["type"] == "IMAGE" }, galleries: galleries.size, gallery_pictures: galleries.sum { it.dig("galleryData", "items").size },
     videos: nodes.count { it["type"] == "VIDEO" }, files: nodes.count { it["type"] == "FILE" }}
  end

  # What a document shows, by the identifiers of the old site. What has none is left to the conversion,
  # which refuses it, or keeps a video of another site as its link.
  def self.media_in(document)
    nodes = nodes_in(document).group_by { it["type"] }
    {
      galleries: nodes.fetch("GALLERY", []).map { media_of it },
      pictures: nodes.fetch("IMAGE", []).flat_map { media_of it },
      videos: nodes.fetch("VIDEO", []).flat_map { media_of it },
      documents: nodes.fetch("FILE", []).flat_map { media_of it }
    }
  end

  def self.media_of(node)
    case node["type"]
    when "GALLERY" then node.dig("galleryData", "items").filter_map { old_id it.dig("image", "media") }
    when "IMAGE" then [old_id(node.dig("imageData", "image"))].compact
    when "VIDEO" then [node.dig("videoData", "video", "src", "id")].compact.map { media_id it }
    when "FILE" then [node.dig("fileData", "src", "id")].compact.map { media_id it }
    else []
    end
  end

  # The document without some of what it shows. A gallery that has nothing left goes too.
  def self.without(gone, node)
    return node if gone.empty? || node["nodes"].blank?

    nodes = node["nodes"].filter_map do |inner|
      next without(gone, inner) unless media_of(inner).to_set.intersect? gone
      next unless inner["type"] == "GALLERY"

      items = inner.dig("galleryData", "items").reject { old_id(it.dig("image", "media")).in? gone }
      inner.merge("galleryData" => inner["galleryData"].merge("items" => items)) if items.any?
    end
    node.merge("nodes" => nodes)
  end

  # The words that go away with them.
  def self.words_with(gone, document)
    words = nodes_in(document).select { media_of(it).to_set.intersect? gone }.flat_map do |node|
      next node.dig("galleryData", "items").select { old_id(it.dig("image", "media")).in? gone }.flat_map { words_of it } if node["type"] == "GALLERY"

      [plain(node), node.dig("imageData", "caption"), node.dig("fileData", "name"), *words_of(node["imageData"].to_h)]
    end
    words.compact.map { it.delete Wix::RichText::INVISIBLE }.compact_blank.uniq
  end

  # A description belongs to the photo, and a gallery shows no titles.
  def self.words_of(picture) = picture.values_at("altText", "title").compact_blank

  def self.old_id(picture) = picture.to_h["src"].to_h.values_at("id", "url").compact.first&.then { media_id it }

  def initialize(document, name:, photos:, files:, links:)
    @document, @name, @photos, @files = document, name, photos, files
    @text = Wix::RichText.new(refuse: method(:refuse), links:)
  end

  def blocks
    @_blocks ||= convert(@document["nodes"]).tap do |blocks|
      after = count_blocks(blocks)
      refuse "had #{counts} and would have #{after}" unless after == counts
      refuse "would not keep its words as they are" unless words_after(blocks) == words
    end
  end

  # What a person has to look at, each with its reason.
  def notes = blocks && @text.notes.uniq

  def counts = @_counts ||= self.class.counts(@document)

  private

  def refuse(reason) = raise(Refused, "#{@name}: #{reason}")

  def convert(nodes, inside: false)
    blocks = nodes.chunk_while { |one, other| @text.takes?(one) && @text.takes?(other) }.flat_map do |group|
      @text.takes?(group.first) ? text(@text.html(group)) : convert_one(group.first, inside:)
    end
    blocks.chunk_while { |*both| both.all? { it[:kind] == "text" } }.flat_map { |same| (same.first[:kind] == "text") ? text(same.pluck(:body).join) : same }
  end

  def convert_one(node, inside:)
    case node["type"]
    when "IMAGE" then [picture(node)]
    when "GALLERY" then [gallery(node)]
    when "VIDEO" then [video(node)]
    when "FILE" then [file(node)]
    when "BUTTON" then button(node)
    when "LAYOUT" then columns(@text.inside(node, "LAYOUT_CELL"), inside:)
    when "TABLE" then table(node, inside:)
    else refuse "a #{node["type"]}, which nobody has seen in this site"
    end
  end

  def text(html) = html.empty? ? [] : [{kind: "text", body: html}]

  def picture(node)
    data = node["imageData"]
    note_words_of data
    {kind: "picture", photo_id: photo(data["image"]), caption: caption_of_picture(node), link: address(data["link"]), size: size(data["containerData"])}
  end

  def gallery(node)
    nothing_inside node
    data = node["galleryData"]
    data["items"].each do |item|
      note_words_of item
      item.dig("image", "link")&.then { @text.note_link it }
    end
    pictures = data["items"].map { photo(it.dig("image", "media") || refuse("a gallery with something that is not a picture")) }
    {kind: "gallery", photo_ids: pictures, layout: data.dig("options", "layout", "type").in?(UNCROPPED) ? "whole" : "squares"}
  end

  def note_words_of(picture) = self.class.words_of(picture).each { @text.note :words_of_picture, it }

  def video(node)
    source = node.dig("videoData", "video", "src").to_h
    return {kind: "video", site_file_id: brought(@files, source["id"]), caption: caption(node)} if source["id"]

    refuse "a video of a site that the player does not know" unless Block::Video.new(link: source["url"]).player
    {kind: "video", link: source["url"], caption: caption(node)}
  end

  def file(node)
    nothing_inside node
    data = node["fileData"]
    {kind: "file", site_file_id: brought(@files, data.dig("src", "id")), label: data["name"]}
  end

  def button(node)
    nothing_inside node
    data = node["buttonData"]
    link = address(data["link"])
    return [{kind: "button", label: data["text"], link:, colour: button_colour(data), place: button_place(data)}] if link

    @text.note :button_without_link, data["text"]
    text("<p><strong>#{ERB::Util.html_escape data["text"]}</strong></p>")
  end

  def button_place(data)
    place = data.dig("containerData", "alignment")
    @text.note :alignment, data["text"] if place == "RIGHT"
    (place == "CENTER") ? "center" : "left"
  end

  # Each version of the editor of Wix wrote it in another place. One that says none has that of the old site, which is red.
  def button_colour(data)
    background = [%w[colors background], %w[background color], %w[backgroundColor]].filter_map { data.dig("styles", *it) }.first or return "red"
    colour = Wix::Colour.new(background)
    if colour.red? then "red"
    elsif colour.yellow? then "yellow"
    else "black"
    end
  end

  def columns(cells, inside:)
    return convert(cells.first["nodes"], inside:) if cells.one?

    refuse "columns inside others" if inside
    refuse "#{cells.size} columns" unless cells.size.in? COLUMN_COUNTS
    [{kind: "columns", count: cells.size.to_s, columns: cells.pluck("nodes").map { convert it, inside: true }}]
  end

  # A cell of ours holds only text. A table with pictures was made to put them beside the words.
  def table(node, inside:)
    rows = @text.inside(node, "TABLE_ROW").map { @text.inside it, "TABLE_CELL" }
    return text(@text.table(rows)) if rows.flatten.all? { |cell| cell["nodes"].all? { @text.takes? it } }

    rows.flat_map { columns it, inside: }
  end

  def caption(node)
    children = node.fetch("nodes", [])
    refuse "a #{node["type"]} with something inside" unless children.all? { it["type"] == "CAPTION" }

    children.map { @text.only_words it }.join(" ").squish.presence
  end

  # The old site keeps it in two places.
  def caption_of_picture(node)
    inside, beside = caption(node), node["imageData"]["caption"].presence
    @text.note :words_of_picture, beside if inside && beside && beside != inside
    inside || beside
  end

  def nothing_inside(node)
    refuse "a #{node["type"]} with something inside" if node["nodes"].present?
  end

  def address(link)
    return unless link
    return @text.lead(link["url"]) if link["url"].present?

    @text.note_link link
    nil
  end

  def photo(picture) = brought(@photos, self.class.old_id(picture))

  def brought(ours, old)
    refuse "a picture, video or file without its identifier" unless old
    id = self.class.media_id(old)
    ours[id].presence || refuse("#{id} was not brought from the old site")
  end

  def size(container)
    width = container&.fetch("width", nil) or return "wide"
    return NAMED_WIDTHS.fetch(width["size"], "wide") unless width["custom"]

    Block::Picture::WIDTHS.min_by { |_, pixels| (pixels - width["custom"].to_i).abs }.first
  end

  def count_blocks(blocks)
    all = blocks.flat_map { flatten it }.group_by { it[:kind] }
    galleries = all.fetch("gallery", [])
    {pictures: all.fetch("picture", []).size, galleries: galleries.size, gallery_pictures: galleries.sum { it[:photo_ids].size },
     videos: all.fetch("video", []).size, files: all.fetch("file", []).size}
  end

  def words
    letters(self.class.nodes_in(@document).map do |node|
      case node["type"]
      when "TEXT" then node["textData"]["text"]
      when "BUTTON" then node["buttonData"]["text"]
      when "IMAGE" then node["imageData"]["caption"] if letters([self.class.plain(node)]).empty?
      end
    end)
  end

  def words_after(blocks)
    letters(blocks.flat_map { flatten it }.map do |block|
      case block[:kind]
      when "text" then Nokogiri::HTML5.fragment(block[:body]).text
      when "button" then block[:label]
      else block[:caption]
      end
    end)
  end

  # Spaces come and go with the lines.
  def letters(pieces) = pieces.join.gsub(/[[:space:]#{Wix::RichText::INVISIBLE}]/o, "")

  def flatten(block) = [block, *block.fetch(:columns, []).flatten.flat_map { flatten it }]
end
