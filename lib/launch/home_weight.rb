# How much a phone downloads to show the home page to its end: the page, its styles, scripts and letters, and of each
# picture the size that a phone chooses. What comes from another site is not counted.
class Launch::HomeWeight
  MOST = 2_000_000
  WIDTH = 390
  # The points of the screen in one of a style sheet.
  DENSITY = 3
  ROOT_FONT = 16
  DEEPEST = 3
  ADDRESS_IN_STYLE = /url\(\s*["']?([^"')]+)/

  def initialize(host) = @host = host

  def problems
    Launch::Visitor.new(@host).visit do |visitor|
      ["/", "/ja"].flat_map do |path|
        parts, broken = parts_of(visitor, path)
        [too_heavy(path, parts), *broken.map { |part, code| "A part of the home page https://#{@host}#{path} does not load, so its weight is not known: #{part} (#{code}). Look at the incidents of the workspace, and try again." }].compact
      end
    end
  end

  private

  def too_heavy(path, parts)
    total = parts.values.sum
    return if total <= MOST

    heaviest = parts.max_by(2, &:last).map { |part, bytes| "#{part} (#{Launch.megabytes bytes})" }.join(" and ")
    "The home page https://#{@host}#{path} weighs #{Launch.megabytes total} on a phone, and at most it can weigh #{Launch.megabytes MOST}. Take away pictures or choose smaller ones. The heaviest are #{heaviest}."
  end

  # Each address once, as a browser does it, with its bytes on the way, and those that did not arrive.
  def parts_of(visitor, path)
    parts, broken = {}, {}
    waiting = [[path, 0]]
    while (address, depth = waiting.shift)
      next if parts.key?(address)

      response = visitor.get(address, "Accept-Encoding" => "gzip")
      parts[address] = response.body.to_s.bytesize
      case response
      when Net::HTTPOK then waiting.concat needed_by(response).map { [it, depth + 1] } if depth < DEEPEST
      when Net::HTTPRedirection then own_path(response["location"])&.then { waiting << [it, depth] }
      else broken[address] = response.code
      end
    end
    [parts, broken]
  end

  def needed_by(response)
    found = case response.content_type
    when "text/html" then in_page(Nokogiri::HTML5(text_of(response)))
    when "text/css" then text_of(response).scan(ADDRESS_IN_STYLE).flatten
    end
    found.to_a.filter_map { own_path it }
  end

  def text_of(response)
    body = (response["content-encoding"] == "gzip") ? ActiveSupport::Gzip.decompress(response.body) : response.body
    body.dup.force_encoding("UTF-8")
  end

  def in_page(page)
    [
      *page.css("link[rel=stylesheet], link[rel=modulepreload], link[rel=icon]").pluck("href"),
      *page.css("script[src], turbo-frame[src], video[poster]").map { it["src"] || it["poster"] },
      *page.css("img").map { picture it },
      *page.css("[style*='url(']").flat_map { it["style"].scan(ADDRESS_IN_STYLE).flatten }
    ].compact
  end

  # The smallest one that fills its place, as the page says how wide that is.
  def picture(img)
    sizes = img["srcset"].to_s.split(/,\s+/).filter_map { |entry| entry.split.then { |address, width| [address, width.to_i] if width&.end_with?("w") } }.sort_by(&:last)
    return img["src"] if sizes.empty?

    wanted = width_of(img["sizes"] || "100vw") * DENSITY
    (sizes.find { |_, width| width >= wanted } || sizes.last).first
  end

  def width_of(sizes)
    chosen = sizes.split(/,(?![^(]*\))/).map(&:strip).find { |size| !size.start_with?("(") || holds?(size) }
    amount, unit = chosen.sub(/\A\(.*\)\s*/, "").match(/([\d.]+)(vw|px|rem)/)&.captures
    {"vw" => WIDTH / 100.0, "px" => 1, "rem" => ROOT_FONT}.fetch(unit, WIDTH / 100.0) * (amount || 100).to_f
  end

  # (min-width: 64rem), or (min-resolution: 2.5dppx) and (max-width: 640px), on a phone.
  def holds?(size)
    size.scan(/\(([^()]*)\)/).flatten.all? do |condition|
      kind, feature, amount, unit = condition.match(/\A(min|max)-(width|resolution):\s*([\d.]+)(px|rem|em|dppx)\z/)&.captures
      next false unless kind

      limit = amount.to_f * (%w[rem em].include?(unit) ? ROOT_FONT : 1)
      phone = (feature == "width") ? WIDTH : DENSITY
      (kind == "min") ? limit <= phone : limit >= phone
    end
  end

  def own_path(address)
    uri = URI.join("https://#{@host}", address)
    uri.request_uri if uri.host == @host && uri.scheme == "https"
  rescue URI::InvalidURIError
    nil
  end
end
