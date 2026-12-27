# Where the links of an old text lead now. One to the old site gets the new address of that page.
class Wix::Links
  OWN = /\A(www\.)?casal\.tokyo\z/i
  WIX = /(\A|\.)(wix|wixsite|wixstatic|usrfiles)\.com\z/i

  # first_address is the one that the old site had before its own domain, such as "example.wixsite.com/casal".
  def initialize(old_addresses: LegacyAddresses.new, first_address: nil)
    @old_addresses, @first_address = old_addresses, first_address
  end

  # Nil when it leads nowhere. Nothing is guessed: the block gets the reason and the detail of what a person
  # has to look at.
  def lead(url, words: nil, &note)
    url = url.to_s.strip
    return url if url.match?(/\A(mailto|tel):\S+\z/i)

    return first(url, &note) if @first_address && url.match?(%r{\Ahttps?://#{Regexp.escape @first_address}(?=[/?#]|\z)}i)

    host, path = url.match(%r{\Ahttps?://([^/?#\s:]+\.[^/?#\s:]+)(?::\d+)?([^?#\s]*)\S*\z}i)&.captures
    case host
    when nil then note.call(:link_dropped, [words, url].compact_blank.join(": ")) && nil
    when OWN then own(path, url, &note)
    when WIX then dying(url, &note)
    else url
    end
  end

  private

  def own(path, url)
    @old_addresses.new_path(path) || Address.normalize_value_for(:path, Address.catalan(Address.decode(path))).tap { yield :unknown_address, url }
  end

  def first(url, &note) = @old_addresses.new_path(url.partition(/#{Regexp.escape @first_address}/i).last[/\A[^?#]*/]) || dying(url, &note)

  def dying(url) = url.tap { yield :ends_with_wix, url }
end
