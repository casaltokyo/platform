# What the old site does not give and somebody has prepared, in a folder outside the repository. Each of these
# can be missing:
#
#   addresses.tsv      old addresses that the repository must not have, written as config/legacy_addresses.tsv
#   authors.tsv        the identifier of a writer in the old site, a tab and the name
#   first_address.txt  the address of the old site before it had its own domain, without https://
#   files/*            what is used instead of an original that the site cannot take, such as a video that is
#                      too heavy. Its name is the identifier of the original, with its own ending
#   pages/*.yml        see Wix::OldPage
class Wix::Folder
  def initialize(path = nil)
    @path = path && Pathname(path)
    raise ArgumentError, "There is no such folder" if @path && !@path.directory?
  end

  def old_addresses = @_old_addresses ||= LegacyAddresses.new(LegacyAddresses::FILE, *file("addresses.tsv"))
  def authors = @_authors ||= file("authors.tsv").flat_map { it.readlines(chomp: true) }.to_h { it.split("\t", 2) }
  def links = Wix::Links.new(old_addresses:, first_address: file("first_address.txt").first&.read&.strip.presence)
  def pages(pictures_of:) = all("pages/*.yml").flat_map { Wix::OldPage.all_in it, old_addresses:, pictures_of: }
  def instead_of(old) = all("files/*").find { File.basename(it, ".*") == File.basename(old, ".*") }

  # Takes a folder that arrives as a tar and is gone afterwards, so that it leaves nothing on the server.
  def self.from(input)
    Dir.mktmpdir do |path|
      system("tar", "--extract", "--directory", path, in: input) or raise ArgumentError, "What arrived is no folder"
      yield new(path)
    end
  end

  private

  def all(pattern) = @path ? @path.glob(pattern).sort : []
  def file(name) = [@path&.join(name)].compact.select(&:exist?)
end
