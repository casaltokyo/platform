class WixGateway < ApplicationGateway
  ADDRESS = "https://www.wixapis.com"
  EVENT_FIELDS = %w[DETAILS TEXTS REGISTRATION URLS]
  # More posts than this with their texts are not known to work.
  POSTS_AT_ONCE = 20
  EVENTS_AT_ONCE = 100
  FILES_AT_ONCE = 100
  ROOT_FOLDER = "media-root"

  self.keys = %i[wix_api_key wix_site_id]

  List = Data.define(:items, :total)

  def posts = whole_list(POSTS_AT_ONCE) { |limit, offset| page_of_posts(limit, offset) }
  def events = whole_list(EVENTS_AT_ONCE) { |limit, offset| page_of_events(limit, offset) }

  # The list of the files is the only one that may come without a total.
  def files
    pages = by_cursor { |cursor| page_of_files(cursor) }
    List.new(items: pages.flat_map(&:items).reject { it["state"] == "DELETED" }, total: pages.first.total)
  end

  # Each folder by its identifier, as "Calçotada / 2024".
  def folders
    names, waiting = {}, [ROOT_FOLDER]
    while (parent = waiting.shift)
      by_cursor { |cursor| page_of_folders(parent, cursor) }.flat_map(&:items).each do |folder|
        id = folder.fetch("id")
        next if names.key? id
        names[id] = [names[parent], folder.fetch("displayName")].compact.join(" / ")
        waiting << id
      end
    end
    names
  end

  # The pictures of a gallery of a page, in its order.
  def gallery(id) = whole_list(FILES_AT_ONCE) { |limit, offset| page_of_gallery(id, limit, offset) }

  # Everybody can read the originals, so the key stays out of the request.
  def original(kind, id, file)
    exchange(Net::HTTP::Get.new(URI(address_of(kind, id)))) do |answer|
      answer.ignore_eof = false
      answer.read_body { file.write it }
    end
  end

  private

  def address_of(kind, id)
    case kind
    when "IMAGE" then "https://static.wixstatic.com/media/#{id}"
    when "VIDEO" then "https://video.wixstatic.com/video/#{id}/file"
    when "DOCUMENT" then "https://#{ServiceKeys[:wix_site_id]}.usrfiles.com/ugd/#{id}"
    end
  end

  def by_cursor
    pages, cursor = [], nil
    loop do
      page, cursor = yield cursor
      pages << page
      return pages if cursor.blank?
    end
  end

  def page_of_files(cursor)
    request = Net::HTTP::Post.new(URI("#{ADDRESS}/site-media/v1/files/query"), "Content-Type" => "application/json")
    request.body = {query: {cursorPaging: {limit: FILES_AT_ONCE, cursor:}.compact}}.to_json
    answer = ask(request)
    paging = answer.fetch("pagingMetadata")
    [List.new(items: answer.fetch("files"), total: paging["total"]), paging.dig("cursors", "next")]
  end

  def page_of_folders(parent, cursor)
    answer = ask(Net::HTTP::Get.new(URI("#{ADDRESS}/site-media/v1/folders?#{{"parentFolderId" => parent, "paging.limit" => FILES_AT_ONCE, "paging.cursor" => cursor}.compact.to_query}")))
    [List.new(items: answer.fetch("folders"), total: nil), answer.dig("nextCursor", "cursors", "next")]
  end

  def page_of_gallery(id, limit, offset)
    gallery = ask(Net::HTTP::Get.new(URI("#{ADDRESS}/progallery/v2/galleries/#{id}?#{{itemLimit: limit, itemOffset: offset}.to_query}"))).fetch("gallery")
    List.new(items: gallery.fetch("items"), total: gallery.fetch("totalItems"))
  end

  def whole_list(limit)
    items, total = [], nil
    loop do
      page = yield limit, items.size
      items.concat page.items
      # A text that is removed between two pages moves the others, and one is skipped. The first total shows it.
      total ||= page.total
      return List.new(items:, total:) if page.items.empty? || items.size >= page.total
    end
  end

  def page_of_posts(limit, offset)
    fields = %w[URL RICH_CONTENT].map { ["fieldsets", it] }
    answer = ask(Net::HTTP::Get.new(URI("#{ADDRESS}/v3/posts?#{URI.encode_www_form [*fields, ["paging.limit", limit], ["paging.offset", offset]]}")))
    List.new(items: answer.fetch("posts"), total: answer.fetch("metaData").fetch("total"))
  end

  def page_of_events(limit, offset)
    request = Net::HTTP::Post.new(URI("#{ADDRESS}/events/v3/events/query"), "Content-Type" => "application/json")
    request.body = {query: {paging: {limit:, offset:}, sort: [{fieldName: "createdDate", order: "ASC"}]}, fields: EVENT_FIELDS, includeDrafts: false}.to_json
    answer = ask(request)
    List.new(items: answer.fetch("events"), total: answer.fetch("pagingMetadata").fetch("total"))
  end

  def ask(request)
    request["Authorization"] = ServiceKeys[:wix_api_key]
    request["wix-site-id"] = ServiceKeys[:wix_site_id]
    JSON.parse(exchange(request).body)
  end
end
