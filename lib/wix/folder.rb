# What the old site does not give and somebody has prepared, in a folder outside the repository. Each of these
# can be missing:
#
#   addresses.tsv      old addresses that the repository must not have, written as config/legacy_addresses.tsv
#   authors.tsv        the identifier of a writer in the old site, a tab and the name
#   first_address.txt  the address of the old site before it had its own domain, without https://
#   census.tsv         the answers to the census of the Patufets, see Wix::Private::Families
#   refunds.tsv        what was given back at Square, which the old site does not know: payment, day, amount
#   orders_without_payment.txt  the numbers of paid orders that rightly have no payment, one in each line
#   totals.tsv         a day and what the payments of its year add up to until then: day, amount
#   form_fields.tsv    what each field of the forms is, see Wix::Private::Messages: field, meaning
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
  def census = table("census.tsv", Wix::Private::Families::COLUMNS)
  def refunds = table("refunds.tsv", %w[payment day amount]).map { {payment: it["payment"] || it.stop("payment"), day: it.date("day") || it.stop("day"), amount: it.yen("amount") || it.stop("amount")} }
  def orders_without_payment = file("orders_without_payment.txt").flat_map { it.readlines(chomp: true) }.map(&:strip).compact_blank
  def totals = table("totals.tsv", %w[day amount]).to_h { [it.date("day") || it.stop("day"), it.yen("amount") || it.stop("amount")] }
  def form_fields = table("form_fields.tsv", %w[field meaning]).to_h { [it["field"], it["meaning"]] }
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
  def table(name, columns) = file(name).flat_map { Wix::Table.new(it, columns:).rows }
  def file(name) = [@path&.join(name)].compact.select(&:exist?)
end
