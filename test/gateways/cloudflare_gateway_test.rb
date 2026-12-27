require "test_helper"

class CloudflareGatewayTest < ActiveSupport::TestCase
  ZONE = "https://api.cloudflare.com/client/v4/zones/zone"

  test "a purge names the tags of this environment only" do
    request = stub_request(:post, "#{ZONE}/purge_cache").with(body: {tags: %w[t-site t-po-1]}, headers: {"Authorization" => "Bearer token", "Content-Type" => "application/json"})
      .to_return(body: {success: true}.to_json)
    cloudflare { it.purge %w[site po-1] }

    assert_requested request
  end

  test "a purge can name addresses" do
    request = stub_request(:post, "#{ZONE}/purge_cache").with(body: {files: %w[https://example.com/a.webp]}).to_return(body: {success: true}.to_json)
    cloudflare { it.purge_addresses %w[https://example.com/a.webp] }

    assert_requested request
  end

  test "too many requests may pass, and a missing permission will not" do
    {429 => ApplicationGateway::Unavailable, 503 => ApplicationGateway::Unavailable, 403 => ApplicationGateway::Refused}.each do |status, expected|
      stub_request(:post, "#{ZONE}/purge_cache").to_return status:, body: {errors: [{code: 10000, message: "Authentication error"}]}.to_json

      assert_equal "api.cloudflare.com: #{status} 10000 Authentication error", assert_raises(expected) { cloudflare { it.purge %w[site] } }.message
    end
  end

  test "an answer without an explanation is told apart by its status" do
    ["<html>", "", "{}", {errors: nil}.to_json].each do |body|
      stub_request(:post, "#{ZONE}/purge_cache").to_return(status: 502, body:)

      assert_equal "api.cloudflare.com: 502", assert_raises(ApplicationGateway::Unavailable) { cloudflare { it.purge %w[site] } }.message
    end
  end

  private

  def cloudflare = on_the_server(cloudflare_api_token: "token", cloudflare_zone_id: "zone") { yield CloudflareGateway.current(part: nil) }
end
