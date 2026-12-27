# The cache in front of the site. What it has to know about the zone is in config/edge.yml.
class CloudflareGateway < ApplicationGateway
  ZONES = "https://api.cloudflare.com/client/v4/zones"

  self.keys = %i[cloudflare_api_token cloudflare_zone_id]

  # A test address can share the zone, and its purges must not reach the pages of the final one.
  def self.name_of(tag) = "#{Rails.env.first}-#{tag}"

  def purge(tags) = change("purge_cache", {tags: tags.map { self.class.name_of it }}, method: "POST")

  def change(path, body, method: "PATCH")
    request = Net::HTTPGenericRequest.new(method, true, true, URI("#{ZONES}/#{ServiceKeys[:cloudflare_zone_id]}/#{path}"),
      "Authorization" => "Bearer #{ServiceKeys[:cloudflare_api_token]}", "Content-Type" => "application/json")
    request.body = body.to_json
    exchange request
  end

  private

  # Nothing that is sent here is about a person.
  def explain(response)
    JSON.parse(response.body).fetch("errors").map { it.values_at("code", "message").join(" ") }.join(", ")
  rescue JSON::ParserError
    nil
  end
end
