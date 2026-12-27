# What the old site does not give and somebody has prepared, in a folder outside the repository. Each of these
# can be missing:
#
#   addresses.tsv      old addresses that the repository must not have, written as config/legacy_addresses.tsv
#   authors.tsv        the identifier of a writer in the old site, a tab and the name
#   first_address.txt  the address of the old site before it had its own domain, without https://
#   pages/*.yml        see Wix::OldPage
class Wix::Folder
  def initialize(path = nil)
    @path = path && Pathname(path)
    raise ArgumentError, "There is no such folder" if @path && !@path.directory?
  end

  def old_addresses = @_old_addresses ||= LegacyAddresses.new(LegacyAddresses::FILE, *file("addresses.tsv"))
  def authors = @_authors ||= file("authors.tsv").flat_map { it.readlines(chomp: true) }.to_h { it.split("\t", 2) }
  def links = Wix::Links.new(old_addresses:, first_address: file("first_address.txt").first&.read&.strip.presence)
  def pages = @path ? @path.glob("pages/*.yml").sort.flat_map { Wix::OldPage.all_in it, old_addresses: } : []

  private

  def file(name) = [@path&.join(name)].compact.select(&:exist?)
end
