# Where the links of an old text lead now. One to the old site gets the new address of that page.
class Wix::Links
  Note = Wix::RichText::Note

  OWN = /\A(www\.)?casal\.tokyo\z/i
  # Its first address, where the name of the site comes before the path.
  FIRST_ADDRESS = /\.wixsite\.com\z/i
  WIX = /(\A|\.)(wix|wixsite|wixstatic|usrfiles)\.com\z/i

  attr_reader :notes

  def initialize(old_addresses: LegacyAddresses.new)
    @old_addresses = old_addresses
    @notes = []
  end

  # Nil when it leads nowhere. Nothing is guessed: a person looks at the notes.
  def lead(url, words: nil)
    url = url.to_s.strip
    return url if url.match?(/\A(mailto|tel):\S+\z/i)

    host, path = url.match(%r{\Ahttps?://([^/?#\s:]+\.[^/?#\s:]+)(?::\d+)?([^?#\s]*)\S*\z}i)&.captures
    case host
    when nil then note(:link_dropped, [words, url].compact_blank.join(": ")) && nil
    when OWN then own(path, url)
    when FIRST_ADDRESS then @old_addresses.new_path(path.sub(%r{\A/[^/]+}, "")) || dying(url)
    when WIX then dying(url)
    else url
    end
  end

  private

  def note(reason, detail) = @notes << Note.new(reason:, detail:)

  # The old address may still get a page, so the link stays.
  def own(path, url)
    @old_addresses.new_path(path) || Address.normalize_value_for(:path, Address.catalan(Address.decode(path))).tap { note :unknown_address, url }
  end

  def dying(url) = url.tap { note :ends_with_wix, url }
end
