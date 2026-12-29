# Follows what our pages link to on this site. A member can lead to a page that is not published yet: the menu then shows
# its name without a link, and a text or a button keeps the link.
class Launch::PageLinks
  MOST_STEPS = 3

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
    response = nil
    MOST_STEPS.times do
      path, query = link.split("?", 2)
      response = visitor.get(Address.decode(path), query:)
      break unless response.is_a?(Net::HTTPRedirection)

      target = URI.join("https://#{@host}", response["location"])
      return "200" unless target.host == @host
      link = target.request_uri
    end
    response.code
  end
end
