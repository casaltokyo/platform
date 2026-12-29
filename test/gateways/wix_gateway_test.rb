require "test_helper"

class WixGatewayTest < ActiveSupport::TestCase
  test "posts come with their texts and addresses, page after page" do
    pages = [(1..20), (21..21)].map { |ids| {posts: ids.map { {id: it.to_s} }, metaData: {total: 21}}.to_json }
    asked = stub_request(:get, %r{\Ahttps://www.wixapis.com/v3/posts\?}).with(headers: {"Authorization" => "key", "wix-site-id" => "site"}).to_return(*pages.map { {body: it} })

    list = wix(&:posts)

    assert_equal [21, 21, "21"], [list.items.size, list.total, list.items.last["id"]]
    assert_requested asked, times: 2
    [0, 20].each { |offset| assert_requested :get, "https://www.wixapis.com/v3/posts?fieldsets=URL&fieldsets=RICH_CONTENT&paging.limit=20&paging.offset=#{offset}" }
  end

  test "activities are asked with what the import needs, and nothing is changed there" do
    stub_request(:post, "https://www.wixapis.com/events/v3/events/query").to_return body: {events: [{id: "a"}], pagingMetadata: {total: 1}}.to_json

    assert_equal ["a"], wix(&:events).items.pluck("id")
    assert_requested(:post, "https://www.wixapis.com/events/v3/events/query") do |request|
      body = JSON.parse(request.body)
      assert_equal [{"limit" => 100, "offset" => 0}, %w[DETAILS TEXTS REGISTRATION URLS], false], [body["query"]["paging"], body["fields"], body["includeDrafts"]]
    end
  end

  test "a site that gives fewer than it says does not keep it asking" do
    asked = stub_request(:get, %r{/v3/posts}).to_return({body: {posts: [{id: "a"}], metaData: {total: 5}}.to_json}, {body: {posts: [], metaData: {total: 5}}.to_json})

    assert_equal [1, 5], wix(&:posts).then { [it.items.size, it.total] }
    assert_requested asked, times: 2
  end

  test "a text that is removed between two pages is missed in the total" do
    stub_request(:get, %r{/v3/posts}).to_return({body: {posts: [{id: "a"}], metaData: {total: 3}}.to_json}, {body: {posts: [{id: "c"}], metaData: {total: 2}}.to_json})

    assert_equal [2, 3], wix(&:posts).then { [it.items.size, it.total] }
  end

  test "the files come page after page, without those that were deleted there" do
    asked = stub_request(:post, "https://www.wixapis.com/site-media/v1/files/query").to_return(
      {body: {files: [{id: "a", state: "OK"}, {id: "b", state: "DELETED"}], pagingMetadata: {total: 3, cursors: {next: "more"}}}.to_json},
      {body: {files: [{id: "c", state: "OK"}], pagingMetadata: {cursors: {next: ""}}}.to_json}
    )

    assert_equal [%w[a c], 2], wix(&:files).then { [it.items.pluck("id"), it.total] }
    assert_requested asked, times: 2
    [{limit: 100}, {limit: 100, cursor: "more"}].each { |paging| assert_requested :post, /files/, body: {query: {cursorPaging: paging}}.to_json }
  end

  test "the folders are named with those that they are in" do
    inside = {"a" => [{id: "b", displayName: "2022"}], "b" => [], "c" => []}
    root = "https://www.wixapis.com/site-media/v1/folders?parentFolderId=media-root&paging.limit=100"
    stub_request(:get, root).to_return body: {folders: [{id: "a", displayName: "Festes"}], nextCursor: {cursors: {next: "more"}}}.to_json
    stub_request(:get, "#{root}&paging.cursor=more").to_return body: {folders: [{id: "c", displayName: "Classes"}], nextCursor: {cursors: {next: ""}}}.to_json
    inside.each do |parent, folders|
      stub_request(:get, "https://www.wixapis.com/site-media/v1/folders?parentFolderId=#{parent}&paging.limit=100").to_return body: {folders:, nextCursor: {cursors: {}}}.to_json
    end

    assert_equal({"a" => "Festes", "b" => "Festes / 2022", "c" => "Classes"}, wix(&:folders))
  end

  test "a gallery of a page comes whole" do
    {0 => 1..100, 100 => 101..112}.each do |offset, ids|
      stub_request(:get, "https://www.wixapis.com/progallery/v2/galleries/g?itemLimit=100&itemOffset=#{offset}").to_return body: {gallery: {totalItems: 112, items: ids.map { {id: it} }}}.to_json
    end

    assert_equal [(1..112).to_a, 112], wix { it.gallery("g") }.then { [it.items.pluck("id"), it.total] }
  end

  test "an original is asked for at its public address, and the key stays here" do
    addresses = {"IMAGE" => "https://static.wixstatic.com/media/x", "VIDEO" => "https://video.wixstatic.com/video/x/file", "DOCUMENT" => "https://site.usrfiles.com/ugd/x"}
    addresses.each do |kind, address|
      stub_request(:get, address).to_return body: kind
      file = StringIO.new
      wix { it.original kind, "x", file }

      assert_equal kind, file.string
      assert_requested(:get, address) { |request| (request.headers.keys & %w[Authorization Wix-Site-Id]).empty? }
    end
  end

  test "an original that is cut on the way has not arrived" do
    server = TCPServer.new("127.0.0.1", 0)
    answering = Thread.new { server.accept.tap { it.readpartial(4096) && it.write("HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\ncut") }.close }

    assert_raises(ApplicationGateway::Unavailable) do
      wix do |gateway|
        gateway.define_singleton_method(:address_of) { |*| "http://127.0.0.1:#{server.addr[1]}/" }
        gateway.original "IMAGE", "x", StringIO.new
      end
    end
  ensure
    answering.kill
    server.close
  end

  test "the private lists are read page after page, and nothing is changed there" do
    {
      contacts: ["contacts/v4/contacts", {contacts: [{id: "a"}], pagingMetadata: {total: 1}}, {"paging.limit" => "1000", "paging.offset" => "0", "fieldsets" => "FULL"}],
      labels: ["contacts/v4/labels", {labels: [{key: "a"}], pagingMetadata: {total: 1}}, {"paging.limit" => "100", "paging.offset" => "0"}],
      plan_orders: ["pricing-plans/v2/orders", {orders: [{id: "a"}], pagingMetadata: {total: 1}}, {"limit" => "50", "offset" => "0"}],
      payments: ["payments/v2/transactions", {transactions: [{transactionId: "a"}], pagination: {total: 1}}, {"limit" => "500", "offset" => "0", "includeRefunds" => "true", "order" => "date:asc"}]
    }.each do |name, (path, body, query)|
      asked = stub_request(:get, "https://www.wixapis.com/#{path}").with(query:).to_return(body: body.to_json)
      assert_equal [1, 1], wix(&name).then { [it.items.size, it.total] }
      assert_requested asked
    end
  end

  test "the orders of the activities come with their tickets" do
    asked = stub_request(:get, "https://www.wixapis.com/events/v1/orders?fieldset=TICKETS&fieldset=DETAILS&limit=200&offset=0").to_return(body: {total: 1, orders: [{orderNumber: "a"}]}.to_json)
    assert_equal [1, 1], wix(&:event_orders).then { [it.items.size, it.total] }
    assert_requested asked
  end

  test "the subscriptions of all the addresses are asked for" do
    asked = stub_request(:post, "https://www.wixapis.com/email-marketing/v1/email-subscriptions/query").with(body: {filter: {}, paging: {limit: 100, offset: 0}}).to_return(body: {subscriptions: [{email: "a@example.com"}], metadata: {total: 1}}.to_json)
    assert_equal 1, wix(&:email_subscriptions).total
    assert_requested asked
  end

  test "the orders of the shop come by cursor and have no total" do
    address = "https://www.wixapis.com/ecom/v1/orders/search"
    stub_request(:post, address).with(body: {search: {cursorPaging: {limit: 100}}}).to_return(body: {orders: [{id: "a"}], metadata: {cursors: {next: "more"}}}.to_json)
    stub_request(:post, address).with(body: {search: {cursorPaging: {limit: 100, cursor: "more"}}}).to_return(body: {orders: [{id: "b"}], metadata: {cursors: {}}}.to_json)
    assert_equal [%w[a b], nil], wix(&:shop_orders).then { [it.items.pluck("id"), it.total] }
  end

  test "the messages of the forms are counted by form" do
    address = "https://www.wixapis.com/form-submission-service/v4/submissions"
    stub_request(:post, "#{address}/namespace/query").with(body: {query: {filter: {namespace: "wix.form_app.form"}, cursorPaging: {limit: 100}}}).to_return(body: {submissions: [{id: "a", formId: "f"}], metadata: {cursors: {next: "more"}}}.to_json)
    stub_request(:post, "#{address}/namespace/query").with(body: {query: {cursorPaging: {limit: 100, cursor: "more"}}}).to_return(body: {submissions: [{id: "b", formId: "g"}], metadata: {}}.to_json)
    stub_request(:post, "#{address}/count").with(body: {formIds: %w[f g], namespace: "wix.form_app.form"}).to_return(body: {formsSubmissionsCount: [{formId: "f", totalCount: 1}, {formId: "g", totalCount: 2}]}.to_json)
    assert_equal [2, 3], wix(&:submissions).then { [it.items.size, it.total] }
  end

  private

  def wix = on_the_server(wix_api_key: "key", wix_site_id: "site") { yield WixGateway.current(part: nil) }
end
