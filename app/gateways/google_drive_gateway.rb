class GoogleDriveGateway < GoogleGateway
  FILES = "https://www.googleapis.com/drive/v3/files"
  UPLOADS = "https://www.googleapis.com/upload/drive/v3/files"
  FOLDER = "application/vnd.google-apps.folder"
  FIELDS = "id,name,mimeType"

  self.scope = "https://www.googleapis.com/auth/drive"
  self.keys = %i[google_activities_folder_id google_service_account]

  NotThere = Class.new(Refused)

  Entry = Data.define(:id, :name, :content_type) do
    def self.from(file) = new(id: file["id"], name: file["name"], content_type: file["mimeType"])

    def folder? = content_type == FOLDER
  end

  def list(folder:)
    entries, page = [], nil
    loop do
      query = {q: "'#{folder}' in parents and trashed = false", fields: "nextPageToken,files(#{FIELDS})", pageSize: 1000,
               includeItemsFromAllDrives: true, pageToken: page}.compact
      answer = JSON.parse(exchange_as_account(Net::HTTP::Get.new(address(FILES, **query))).body)
      entries.concat answer["files"].map { Entry.from it }
      page = answer["nextPageToken"] or return entries
    end
  end

  # The one folder that was given to us for those of the activities.
  def activities_folder = ServiceKeys[:google_activities_folder_id]

  # What was made with this mark, which only we see. Drive takes two files with one name, so look before making one
  # again.
  def find(mark:, folder:)
    query = "'#{folder}' in parents and appProperties has { key='casal' and value='#{mark}' } and trashed = false"
    request = Net::HTTP::Get.new(address(FILES, q: query, fields: "files(#{FIELDS})", includeItemsFromAllDrives: true))
    JSON.parse(exchange_as_account(request).body)["files"].first&.then { Entry.from it }
  end

  def create_folder(name:, parent:, mark:)
    entry_from json_request(address(FILES, fields: FIELDS), {name:, mimeType: FOLDER, parents: [parent], appProperties: {casal: mark}})
  end

  def rename(id, name) = change(id, name:)

  # To the bin of the drive, which empties itself after 30 days. Drive gives the same answer for one that is gone and
  # for one that somebody moved where we cannot see it, so that is an error.
  def remove(id) = change(id, trashed: true)

  # A Google document has no content of its own and is read as: another type, such as text/markdown.
  def read(id, as: nil)
    uri = as ? address("#{FILES}/#{id}/export", mimeType: as) : address("#{FILES}/#{id}", alt: "media")
    content = exchange_as_account(Net::HTTP::Get.new(uri)).body
    as&.start_with?("text/") ? content.force_encoding("UTF-8") : content
  end

  # In two requests, because Drive takes at most 5 MB in one.
  def upload(file, name:, content_type:, folder:, mark:)
    start = json_request(address(UPLOADS, uploadType: "resumable", fields: FIELDS), {name:, parents: [folder], appProperties: {casal: mark}})
    start["X-Upload-Content-Type"] = content_type
    content = Net::HTTP::Put.new(URI(exchange_as_account(start)["Location"]), "Content-Type" => content_type, "Content-Length" => file.size.to_s)
    file.rewind
    content.body_stream = file
    entry_from content
  end

  private

  def change(id, **changes) = entry_from(json_request(address("#{FILES}/#{id}", fields: FIELDS), changes, method: Net::HTTP::Patch))

  def failure_in(response, host) = (response.code == "404") ? NotThere.new(super.message) : super

  # 308 says that only a part of an upload arrived.
  def temporary?(response) = super || response.code == "308"

  def address(base, **query) = URI("#{base}?#{{supportsAllDrives: true, **query}.to_query}")

  def entry_from(request) = Entry.from(JSON.parse(exchange_as_account(request).body))
end
