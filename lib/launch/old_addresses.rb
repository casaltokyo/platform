# Follows every address of the old site, and the short ones on paper, to the page where it has to end.
class Launch::OldAddresses
  # others are more of them, one in each line, from a list that is not in the repository. What follows a tab is where
  # it leads, as in the files of the import.
  def initialize(host, others: [])
    @host = host
    @others = others.reject { it.blank? || it.start_with?("#") }.to_h { |line| line.split("\t").map { Address.decode it.strip }.values_at(0, 1) }
  end

  def problems = Launch::Visitor.new(@host).visit { |visitor| list.filter_map { |path| problem(visitor, path) } }

  # Each one in both languages, except those that existed only in Japanese.
  def list
    from_us = [*legacy.lines.keys, *Address.where(kind: %w[wix short]).pluck(:path), *@others.keys]
    from_us.flat_map { it.match?(%r{\A/ja(/|\z)}) ? it : [it, Address.in_language(:ja, it)] }.map { it.sub("/*", "/something") }.uniq
  end

  private

  def legacy = @_legacy ||= LegacyAddresses.new

  def problem(visitor, path)
    first = visitor.get(path)
    return wrong_page(path, path) if first.is_a? Net::HTTPOK
    return not_there(path, first) unless first.is_a? Net::HTTPRedirection

    target = URI.join("https://#{@host}", first["location"])
    return "#{link path} sends people to another site, #{target.host}. Correct where it leads in config/legacy_addresses.tsv." unless target.host == @host
    return "#{link path} leads to an address without https. This is a fault of the platform: tell whoever maintains it." unless target.scheme == "https"

    last = visitor.get(Address.decode(target.path), query: target.query)
    if last.is_a? Net::HTTPRedirection then "#{link path} needs more than one step to arrive. Make it lead to the last page, in config/legacy_addresses.tsv."
    elsif !last.is_a?(Net::HTTPOK) then not_there(path, last, target.path)
    elsif !first.is_a?(Net::HTTPMovedPermanently) then "#{link path} leads to its new page only for now (#{first.code}), so search engines keep the old one. This is a fault of the platform: tell whoever maintains it."
    else wrong_page(path, target.path)
    end
  end

  def wrong_page(path, arrived)
    expected = page_of(path)
    "#{link path} leads to #{arrived}, and it should lead to #{expected}. Correct where it leads in config/legacy_addresses.tsv." if expected && Address.ways_to_find(arrived).exclude?(expected)
  end

  # Nil when nobody has written it down. What somebody has published at an old address since goes before the lists, and a
  # page of the lists can have moved.
  def page_of(path)
    here = Address.leading_from(path)
    return here.destination if here && !here.wix?

    new_path = @others[path] || @others[Address.catalan(path)] || legacy.new_path(path) or return
    Address.leading_from(new_path)&.destination || Address.normalize_value_for(:path, new_path)
  end

  def not_there(path, response, target = nil)
    on_the_way = ", which leads to #{target}," if target
    return "#{link path}#{on_the_way} fails (#{response.code}). Look at the incidents of the workspace, and try again." unless response.is_a? Net::HTTPNotFound

    new_path = target || legacy.new_path(path)
    todo = new_path ? "Publish the page #{Address.catalan(new_path)}, or let the old address lead to another one in config/legacy_addresses.tsv" : "Say where it leads in config/legacy_addresses.tsv"
    "#{link path}#{on_the_way} answers \"not found\". #{todo}."
  end

  def link(path) = "https://#{@host}#{path}"
end
