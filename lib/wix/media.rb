class Wix::Media
  attr_reader :links

  def initialize(links:, test_data:)
    @links, @test_data = links, test_data
  end

  def photos = @_photos ||= ours("Photo")
  def files = @_files ||= ours("SiteFile")

  def photo(old, name:) = find(photos, old, name)
  def file(old, name:) = find(files, old, name)

  def venue(name:, address:)
    rows = ImportedRecord.wix
    row = rows.find_or_initialize_by(outside_id: "venue #{Digest::SHA256.hexdigest [name, address].to_json}")
    return (row.record_id unless row.deleted?) if row.persisted?

    # The site has its name in one language, or in both at once.
    row.update! record: Venue.find_by(name_ca: name, address:) || Venue.create!(name_ca: name, name_ja: name, address:, test_data: @test_data), test_data: @test_data
    row.record_id
  end

  private

  def ours(type) = ImportedRecord.wix.where(record_type: type).pluck(:outside_id, :record_id).to_h

  def find(ours, old, name)
    ours[Wix::RichContent.media_id(old)].presence || raise(Wix::RichContent::Refused, "#{name}: #{old} was not brought from the old site")
  end
end
