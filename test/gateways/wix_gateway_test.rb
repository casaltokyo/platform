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

  private

  def wix = on_the_server(wix_api_key: "key", wix_site_id: "site") { yield WixGateway.current(part: nil) }
end
