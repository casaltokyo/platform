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
        next if code == "200"

        todo = (code == "404") ? "leads to a page that visitors cannot open (404). Publish that page, or take the link out." : "fails (#{code}). Look at the incidents of the workspace, and try again."
        "The link to #{link} in #{pages.map { "https://#{@host}#{it}" }.join ", "} #{todo}"
      end
    end
  end

  private

  # link => the addresses of the pages that have it. A page with one text shows it at the address of the other language too,
  # with the links of that language.
  def links
    I18n.available_locales.product(owners).each_with_object({}) do |(language, owner), all|
      edition = owner.edition_for(language)
      edition.load_texts
      ours = edition.shown_blocks.flat_map(&:links).filter_map { from_here it, language }
      ours.uniq.each { (all[it] ||= []) << Address.in_language(language, owner.path) }
    end
  end

  # Nil when it leads to another site. A link can also have our whole address, which nothing changes to the language of
  # the page.
  def from_here(link, language)
    path = link[%r{\A(?:https?:)?//#{Regexp.escape(@host)}(/.*)}i, 1] || (Address.link_in(language, link) if Address.of_site?(link))
    path && path[/\A[^#]+/]
  end

  def owners = Edition.live.order(:id).includes(:owner).map(&:owner).uniq.select { it.has_page? && it.class.on_site? && it.visible? }

  def code_of(visitor, link)
    address = URI("https://#{@host}#{URI::RFC2396_PARSER.escape(link, NOT_ENCODED)}")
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
