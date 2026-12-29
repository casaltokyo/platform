class WixGateway < ApplicationGateway
  ADDRESS = "https://www.wixapis.com"
  EVENT_FIELDS = %w[DETAILS TEXTS REGISTRATION URLS]
  # More posts than this with their texts are not known to work.
  POSTS_AT_ONCE = 20
  EVENTS_AT_ONCE = 100
  FILES_AT_ONCE = 100
  CONTACTS_AT_ONCE = 1000
  LABELS_AT_ONCE = 100
  SUBSCRIPTIONS_AT_ONCE = 50
  EVENT_ORDERS_AT_ONCE = 200
  PLAN_ORDERS_AT_ONCE = 50
  SHOP_ORDERS_AT_ONCE = 100
  PAYMENTS_AT_ONCE = 500
  SUBMISSIONS_AT_ONCE = 100
  FORMS = "wix.form_app.form"
  ROOT_FOLDER = "media-root"
  # Those that Wix can sort by. The first one is its own.
  FILE_ORDERS = [nil, "displayName", "sizeInBytes", "updatedDate"]

  self.keys = %i[wix_api_key wix_site_id]

  List = Data.define(:items, :total)

  def posts = whole_list(POSTS_AT_ONCE) { |limit, offset| page_of_posts(limit, offset) }
  def events = whole_list(EVENTS_AT_ONCE) { |limit, offset| page_of_events(limit, offset) }

  # Wix may give no total for this list. Files that are equal in what it is sorted by change places between two
  # pages, so that one comes twice and another one never. Those that are missing come in another order.
  def files
    found, total = {}, nil
    FILE_ORDERS.each do |order|
      pages = by_cursor { |cursor| page_of_files(cursor, order) }
      came = pages.flat_map(&:items)
      came.each { found[it.fetch("id")] ||= it }
      total ||= pages.first.total
      break if total ? found.size >= total : came.pluck("id").sort == found.keys.sort
    end
    deleted, there = found.values.partition { it["state"] == "DELETED" }
    List.new(items: there, total: total&.-(deleted.size))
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

  def gallery(id) = whole_list(FILES_AT_ONCE) { |limit, offset| page_of_gallery(id, limit, offset) }

  # What only the private import reads. A list without a total has nothing that it can be compared with.
  def contacts = whole_list(CONTACTS_AT_ONCE) { |limit, offset| page_by_address("contacts/v4/contacts", "contacts", {"paging.limit" => limit, "paging.offset" => offset, "fieldsets" => "FULL"}) }
  def labels = whole_list(LABELS_AT_ONCE) { |limit, offset| page_by_address("contacts/v4/labels", "labels", {"paging.limit" => limit, "paging.offset" => offset}, paging: "metadata") }
  def plan_orders = by_cursor { |offset| page_of_plan_orders(offset.to_i) }.then { List.new(items: it.flat_map(&:items), total: nil) }
  def payments = whole_list(PAYMENTS_AT_ONCE) { |limit, offset| page_by_address("payments/v2/transactions", "transactions", {limit:, offset:, includeRefunds: true, order: "date:asc"}, paging: "pagination") }
  def event_orders = whole_list(EVENT_ORDERS_AT_ONCE) { |limit, offset| page_of_event_orders(limit, offset) }

  # Wix only answers about addresses that it is asked for. Without them it gives some, and says that those are all.
  def email_subscriptions(addresses)
    answers = addresses.each_slice(SUBSCRIPTIONS_AT_ONCE).map { subscriptions_of it }
    List.new(items: answers.flat_map(&:items), total: answers.sum(&:total))
  end

  def shop_orders = by_cursor { |cursor| page_of_shop_orders(cursor) }.then { List.new(items: it.flat_map(&:items), total: nil) }

  def submissions
    items = by_cursor { |cursor| page_of_submissions(cursor) }.flat_map(&:items)
    forms = items.pluck("formId").uniq
    List.new(items:, total: forms.empty? ? 0 : number_of_submissions(forms))
  end

  # Everybody can read the originals, so the key stays out of the request.
  def original(kind, id, file)
    exchange(Net::HTTP::Get.new(URI(address_of(kind, id)))) { |answer| answer.read_body { file.write it } }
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

  def page_of_files(cursor, order)
    # A cursor brings its order along.
    sort = [{fieldName: order, order: "ASC"}] if order && !cursor
    answer = post("site-media/v1/files/query", {query: {sort:, cursorPaging: {limit: FILES_AT_ONCE, cursor:}.compact}.compact})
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
    answer = post("events/v3/events/query", {query: {paging: {limit:, offset:}, sort: [{fieldName: "createdDate", order: "ASC"}]}, fields: EVENT_FIELDS, includeDrafts: false})
    List.new(items: answer.fetch("events"), total: answer.fetch("pagingMetadata").fetch("total"))
  end

  def page_by_address(path, name, query, paging: "pagingMetadata")
    answer = ask(Net::HTTP::Get.new(URI("#{ADDRESS}/#{path}?#{query.to_query}")))
    List.new(items: answer.fetch(name), total: answer.fetch(paging).fetch("total"))
  end

  def page_of_event_orders(limit, offset)
    fields = %w[TICKETS DETAILS].map { ["fieldset", it] }
    answer = ask(Net::HTTP::Get.new(URI("#{ADDRESS}/events/v1/orders?#{URI.encode_www_form [*fields, ["limit", limit], ["offset", offset]]}")))
    List.new(items: answer.fetch("orders"), total: answer.fetch("total"))
  end

  def page_of_plan_orders(offset)
    answer = ask(Net::HTTP::Get.new(URI("#{ADDRESS}/pricing-plans/v2/orders?#{{limit: PLAN_ORDERS_AT_ONCE, offset:}.to_query}")))
    items = answer.fetch("orders")
    [List.new(items:, total: nil), (offset + items.size if answer.fetch("pagingMetadata").fetch("hasNext"))]
  end

  def subscriptions_of(addresses)
    answer = post("email-marketing/v1/email-subscriptions/query", {filter: {email: {"$in" => addresses}}, paging: {limit: SUBSCRIPTIONS_AT_ONCE, offset: 0}})
    List.new(items: answer.fetch("subscriptions"), total: answer.fetch("metadata").fetch("total"))
  end

  def page_of_shop_orders(cursor)
    answer = post("ecom/v1/orders/search", {search: {cursorPaging: {limit: SHOP_ORDERS_AT_ONCE, cursor:}.compact}})
    [List.new(items: answer.fetch("orders"), total: nil), answer.dig("metadata", "cursors", "next")]
  end

  def page_of_submissions(cursor)
    # A cursor brings its filter along.
    query = cursor ? {cursorPaging: {limit: SUBMISSIONS_AT_ONCE, cursor:}} : {filter: {namespace: FORMS}, cursorPaging: {limit: SUBMISSIONS_AT_ONCE}}
    answer = post("form-submission-service/v4/submissions/namespace/query", {query:})
    [List.new(items: answer.fetch("submissions"), total: nil), answer.dig("metadata", "cursors", "next")]
  end

  def number_of_submissions(forms)
    post("form-submission-service/v4/submissions/count", {formIds: forms, namespace: FORMS}).fetch("formsSubmissionsCount").sum { it.fetch("totalCount") }
  end

  def post(path, body)
    ask(Net::HTTP::Post.new(URI("#{ADDRESS}/#{path}"), "Content-Type" => "application/json").tap { it.body = body.to_json })
  end

  def ask(request)
    request["Authorization"] = ServiceKeys[:wix_api_key]
    request["wix-site-id"] = ServiceKeys[:wix_site_id]
    JSON.parse(exchange(request).body)
  end
end
