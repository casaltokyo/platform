# Where each address of the site before this one leads, from config/legacy_addresses.tsv: the old address,
# a tab and the new one, both in Catalan. The same address in Japanese leads to the Japanese page without a
# line of its own, so an old one with /ja existed only there. An old one that ends in /* is everything below.
#
# An address leads to a record, so one whose page does not exist yet waits for the next call. Each start of
# the server makes one.
class LegacyAddresses
  FILE = Rails.root.join("config/legacy_addresses.tsv")

  attr_reader :lines

  def initialize(file = FILE)
    @lines = file.readlines(chomp: true).reject { it.start_with? "#" }.to_h { |line| line.split("\t", -1).map { Address.normalize_value_for :path, it } }
  end

  # Gives the old addresses whose new one has nobody yet.
  def write
    changed = addresses.reject { |old, _| lines[old] == old }.values.compact.select(&:changed?)
    # A purge for each would be one for every page of the site.
    EdgePurge.once_for_everything { Address.transaction { changed.each(&:save!) } } if changed.any?
    addresses.select { |_, address| address.nil? }.keys
  end

  # Nil when it is not in the list.
  def new_path(old) = Address.ways_to_find(old).lazy.filter_map { lines[it] }.first

  private

  # What the board has given another use stays as it is, and so does an address that is the same in both sites.
  def addresses
    @_addresses ||= lines.to_h do |old, new|
      address = known[old] || Address.new(path: old, kind: "wix")
      target = target_of(new)
      address.assign_attributes(**target) if target && address.wix?
      [old, (address if target)]
    end
  end

  def target_of(path)
    if known[path] then known[path].slice(:owner_type, :owner_id, :place).symbolize_keys
    elsif Address.without_record?(path) then {owner_type: nil, owner_id: nil, place: path}
    end
  end

  def known = @_known ||= Address.where(path: lines.flatten).index_by(&:path)
end
