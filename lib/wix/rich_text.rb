# The paragraphs, titles, lists and tables of a text of the old site, as HTML.
class Wix::RichText
  KINDS = %w[BLOCKQUOTE BULLETED_LIST DIVIDER HEADING ORDERED_LIST PARAGRAPH]
  # Chosen letter by letter, often by a paste. The page has its own.
  LEFT_OUT = %w[FONT_SIZE]
  TAGS = {highlight: "mark", bold: "strong", italic: "em", underline: "u"}
  BOLD_FROM = 600
  INVISIBLE = "\u200B\uFEFF"

  Note = Data.define(:reason, :detail)
  Run = Data.define(:text, :styles, :link)

  attr_reader :notes

  # refuse is called with the reason, and does not come back.
  def initialize(refuse:, links:)
    @refuse, @links = refuse, links
    @notes = []
  end

  def note(reason, detail) = @notes << Note.new(reason:, detail:)

  # What is in a node that holds only one kind.
  def inside(node, type)
    other = node["nodes"].find { it["type"] != type }
    @refuse.call "a #{other["type"]} in a #{node["type"]}" if other
    node["nodes"]
  end

  # Where the address of an old link leads now, or nil.
  def lead(url, words: nil) = @links.lead(url, words:) { |reason, detail| note reason, detail }

  def takes?(node) = node["type"].in?(KINDS)

  # On the old site a paragraph had no space around it, and writers left an empty one to make some. So those
  # that touch are lines of one paragraph here.
  def html(nodes)
    nodes.chunk_while { |*both| both.all? { it["type"] == "PARAGRAPH" && !empty?(it) } }.map { |group| (group.first["type"] == "PARAGRAPH") ? paragraph(group) : element(group.first) }.join
  end

  def table(rows)
    cells = rows.map { |cells| "<tr>#{cells.map { "<td>#{html it["nodes"]}</td>" }.join}</tr>" }
    "<figure><table><tbody>#{cells.join}</tbody></table></figure>"
  end

  def plain(node) = Wix::RichContent.nodes_in(node).map { it.dig("textData", "text") }.join

  # For a place that shows words and nothing else.
  def only_words(node)
    Wix::RichContent.nodes_in(node).each do |inside|
      next if inside["type"] == "PARAGRAPH"
      @refuse.call "a #{inside["type"]} in a #{node["type"]}" unless inside["type"] == "TEXT"

      data = inside["textData"]
      data.fetch("decorations", []).each { note_link it.dig("linkData", "link"), data["text"] if it["type"] == "LINK" }
    end
    plain node
  end

  # That of a link that no block can hold.
  def note_link(link, words = nil)
    place = link.values_at("url", "anchor").compact_blank.first or return
    note :link_left_out, [words, place].compact.join(": ")
  end

  private

  def empty?(node) = plain(node).delete(INVISIBLE).blank?

  def paragraph(nodes)
    lines = nodes.map { line it }.compact_blank
    lines.empty? ? "" : "<p>#{lines.join "<br>"}</p>"
  end

  def element(node)
    case node["type"]
    when "DIVIDER" then divider(node)
    when "HEADING" then heading(node)
    when "BLOCKQUOTE" then "<blockquote>#{html node["nodes"]}</blockquote>"
    when "BULLETED_LIST" then "<ul>#{items node}</ul>"
    when "ORDERED_LIST" then "<ol#{start node}>#{items node}</ol>"
    else @refuse.call "a #{node["type"]} among paragraphs"
    end
  end

  def divider(node)
    @refuse.call "a DIVIDER with something inside" if node["nodes"].present?
    "<hr>"
  end

  # The editor of the workspace has two levels.
  def heading(node)
    level = (node["headingData"]["level"] > 2) ? 3 : 2
    line(node).then { it.empty? ? "" : "<h#{level}>#{it}</h#{level}>" }
  end

  def items(list) = inside(list, "LIST_ITEM").map { "<li>#{item it}</li>" }.join

  def item(node) = inside(node, "PARAGRAPH").map { line it }.compact_blank.join("<br>")

  def start(list)
    first = list.dig("orderedListData", "start").to_i
    %( start="#{first}") if first > 1
  end

  def line(node)
    note :alignment, plain(node).squish.truncate(40) if node.dig("#{node["type"].downcase}Data", "textStyle", "textAlignment").in?(%w[CENTER RIGHT]) && !empty?(node)
    runs = node["nodes"].map { run it }.reject { it.text.empty? }
    return "" if runs.all? { it.text.blank? }

    runs.chunk_while { |one, other| one.link == other.link }.map { |linked| in_link(linked) }.join.strip
  end

  def in_link(runs)
    words = runs.chunk_while { |one, other| one.styles == other.styles }.map { |same| styled same.map(&:text).join, same.first.styles }.join
    runs.first.link ? %(<a href="#{ERB::Util.html_escape runs.first.link}">#{words}</a>) : words
  end

  def styled(text, styles)
    words = ERB::Util.html_escape(text).gsub("\n", "<br>")
    TAGS.slice(*styles).values.reverse.reduce(words) { |inside, tag| "<#{tag}#{%( style="#{SafeText::HIGHLIGHT}") if tag == "mark"}>#{inside}</#{tag}>" }
  end

  def run(node)
    @refuse.call "a #{node["type"]} among words" unless node["type"] == "TEXT"

    data = node["textData"]
    decorations = data.fetch("decorations", [])
    styles = decorations.filter_map { style it, data["text"] }
    link = decorations.find { it["type"] == "LINK" }&.then { lead it.dig("linkData", "link", "url"), words: data["text"] }
    styles -= %i[highlight underline] if link
    Run.new(text: data["text"].delete(INVISIBLE), styles: TAGS.keys & styles, link:)
  end

  # The value of one that was taken off again is false, or a light weight.
  def style(decoration, words)
    case decoration["type"]
    when "BOLD" then :bold if decoration.fetch("fontWeightValue", BOLD_FROM) >= BOLD_FROM
    when "ITALIC" then :italic unless decoration["italicData"] == false
    when "UNDERLINE" then :underline unless decoration["underlineData"] == false
    when "COLOR" then :highlight if Wix::Colour.new(decoration.dig("colorData", "foreground")).chosen?
    # It led to a place in the same text.
    when "ANCHOR" then note(:anchor, words) && nil
    when "LINK", *LEFT_OUT then nil
    else @refuse.call "words with #{decoration["type"]}, which nobody has seen in this site"
    end
  end
end
