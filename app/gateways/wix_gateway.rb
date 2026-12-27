class WixGateway < ApplicationGateway
  ADDRESS = "https://www.wixapis.com"
  EVENT_FIELDS = %w[DETAILS TEXTS REGISTRATION URLS]
  # More posts than this with their texts are not known to work.
  POSTS_AT_ONCE = 20
  EVENTS_AT_ONCE = 100

  self.keys = %i[wix_api_key wix_site_id]

  List = Data.define(:items, :total)

  def posts = whole_list(POSTS_AT_ONCE) { |limit, offset| page_of_posts(limit, offset) }
  def events = whole_list(EVENTS_AT_ONCE) { |limit, offset| page_of_events(limit, offset) }

  private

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
