class GoogleDriveGateway < GoogleGateway
  FILES = "https://www.googleapis.com/drive/v3/files"
  UPLOADS = "https://www.googleapis.com/upload/drive/v3/files"
  FOLDER = "application/vnd.google-apps.folder"
  FIELDS = "id,name,mimeType"

  self.scope = "https://www.googleapis.com/auth/drive"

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

  # Drive allows two folders with one name: look with list before creating one again.
  def create_folder(name:, parent:)
    entry_from json_request(address(FILES, fields: FIELDS), name:, mimeType: FOLDER, parents: [parent])
  end

  # A Google document has no content of its own and is read as: another type, such as text/markdown.
  def read(id, as: nil)
    uri = as ? address("#{FILES}/#{id}/export", mimeType: as) : address("#{FILES}/#{id}", alt: "media")
    content = exchange_as_account(Net::HTTP::Get.new(uri)).body
    as&.start_with?("text/") ? content.force_encoding("UTF-8") : content
  end

  # In two requests, because Drive takes at most 5 MB in one.
  def upload(file, name:, content_type:, folder:)
    start = json_request(address(UPLOADS, uploadType: "resumable", fields: FIELDS), name:, parents: [folder])
    start["X-Upload-Content-Type"] = content_type
    content = Net::HTTP::Put.new(URI(exchange_as_account(start)["Location"]), "Content-Type" => content_type, "Content-Length" => file.size.to_s)
    file.rewind
    content.body_stream = file
    entry_from content
  end

  private

  # 308 says that only a part of an upload arrived.
  def temporary?(response) = super || response.code == "308"

  def address(base, **query) = URI("#{base}?#{{supportsAllDrives: true, **query}.to_query}")

  def json_request(uri, **body)
    Net::HTTP::Post.new(uri, "Content-Type" => "application/json; charset=UTF-8").tap { it.body = body.to_json }
  end

  def entry_from(request) = Entry.from(JSON.parse(exchange_as_account(request).body))
end
