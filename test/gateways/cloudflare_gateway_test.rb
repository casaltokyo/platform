require "test_helper"

class CloudflareGatewayTest < ActiveSupport::TestCase
  ZONE = "https://api.cloudflare.com/client/v4/zones/zone"

  test "a purge names the tags of this environment only" do
    request = stub_request(:post, "#{ZONE}/purge_cache").with(body: {tags: %w[t-site t-po-1]}, headers: {"Authorization" => "Bearer token", "Content-Type" => "application/json"})
      .to_return(body: {success: true}.to_json)
    cloudflare { it.purge %w[site po-1] }

    assert_requested request
  end

  test "a setting is changed" do
    request = stub_request(:patch, "#{ZONE}/settings/rum").with(body: {value: "on"}).to_return(body: {success: true}.to_json)
    cloudflare { it.change "settings/rum", {value: "on"} }

    assert_requested request
  end

  test "too many requests may pass, and a missing permission will not" do
    {429 => ApplicationGateway::Unavailable, 503 => ApplicationGateway::Unavailable, 403 => ApplicationGateway::Refused}.each do |status, expected|
      stub_request(:post, "#{ZONE}/purge_cache").to_return status:, body: {errors: [{code: 10000, message: "Authentication error"}]}.to_json

      assert_equal "api.cloudflare.com: #{status} 10000 Authentication error", assert_raises(expected) { cloudflare { it.purge %w[site] } }.message
    end
  end

  test "an answer that is not JSON is told apart by its status" do
    stub_request(:post, "#{ZONE}/purge_cache").to_return status: 502, body: "<html>"

    assert_equal "api.cloudflare.com: 502", assert_raises(ApplicationGateway::Unavailable) { cloudflare { it.purge %w[site] } }.message
  end

  private

  def cloudflare = on_the_server(cloudflare_api_token: "token", cloudflare_zone_id: "zone") { yield CloudflareGateway.current(part: nil) }
end
