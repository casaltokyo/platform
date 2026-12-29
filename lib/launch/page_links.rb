# Follows what our pages link to on this site. A member can lead to a page that is not published yet: the menu then shows
# its name without a link, and a text or a button keeps the link.
class Launch::PageLinks
  MOST_STEPS = 3
  # What a browser encodes in a link. What is encoded already stays as it is.
  NOT_ENCODED = %r{[^-_.!~*'()a-zA-Z\d;/?:@&=+$,%]|%(?!\h\h)}

  def initialize(host) = @host = host

  def problems
    Launch::Visitor.new(@host).visit do |visitor|
      links.filter_map do |link, pages|
        code = code_of(visitor, link)
        "The link to #{link} in #{pages.map { "https://#{@host}#{it}" }.join ", "} leads to a page that visitors cannot open (#{code}). Publish that page, or take the link out." unless code == "200"
      end
    end
  end

  private

  # link => the addresses of the pages that have it.
  def links
    texts.each_with_object({}) do |edition, all|
      language = edition.language.to_sym
      edition.load_texts
      ours = edition.shown_blocks.flat_map(&:links).select { Address.of_site? it }.map { Address.link_in(language, it)[/\A[^#]+/] }
      ours.uniq.each { (all[it] ||= []) << Address.in_language(language, edition.owner.path) }
    end
  end

  def texts = Edition.live.order(:id).includes(:owner).select { it.owner.has_page? && it.owner.class.on_site? && it.owner.visible? }

  def code_of(visitor, link)
    address = URI.join("https://#{@host}", URI::RFC2396_PARSER.escape(link, NOT_ENCODED))
    response = nil
    MOST_STEPS.times do
      response = visitor.open(address)
      break unless response.is_a?(Net::HTTPRedirection)

      address = URI.join(address, response["location"])
      return "200" unless address.host == @host
    end
    response.code
  end
end
