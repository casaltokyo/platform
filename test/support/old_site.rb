require_relative "old_text"

module OldSite
  include OldText

  private

  def old_post(id, title, *nodes, path: "/single-post/#{id}", language: "ca", date: "2021-05-02T01:00:00Z", **more)
    {"id" => id, "title" => title, "language" => language, "firstPublishedDate" => date, "url" => {"path" => path}, "richContent" => document(*nodes.presence || [paragraph("Hola")]), **more.deep_stringify_keys}
  end

  def old_event(id, title, *nodes, status: "ENDED", starts: "2021-12-04T09:00:00Z", ends: "2021-12-04T12:00:00Z", price: "5000", **more)
    {"id" => id, "title" => title, "slug" => id, "status" => status, "createdDate" => "2021-10-01T01:00:00Z", "updatedDate" => "2021-11-20T01:00:00Z", "dateAndTimeSettings" => {"startDate" => starts, "endDate" => ends},
     "registration" => {"type" => "TICKETING", "tickets" => {"highestPrice" => {"value" => price}}}, "description" => document(*nodes.presence || [paragraph("Un sopar")]), **more.deep_stringify_keys}
  end

  def brought(record, as:, **) = ImportedRecord.create!(source: "wix", outside_id: as, record:, **)

  # files are those of the prepared folder, and originals those of the old site.
  def import(posts: [], events: [], files: {}, originals: {}, galleries: {}, **)
    Fake::WixGateway.old_posts, Fake::WixGateway.old_events = posts, events
    Fake::WixGateway.originals, Fake::WixGateway.old_galleries = originals, galleries
    in_folder(files) { |folder| Wix::Importer.new(gateway: WixGateway.current(part: nil), folder:, **).run }
  end

  def in_folder(files)
    Dir.mktmpdir do |folder|
      files.each { |name, content| Pathname(folder).join(name).tap { it.dirname.mkpath }.binwrite content }
      yield Wix::Folder.new(folder)
    end
  end

  def here(id) = ImportedRecord.find_by!(outside_id: id)
end
