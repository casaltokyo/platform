# The cache in front of the site. What it has to know about the zone is in config/edge.yml.
class CloudflareGateway < ApplicationGateway
  ZONES = "https://api.cloudflare.com/client/v4/zones"

  self.keys = %i[cloudflare_api_token cloudflare_zone_id]

  # Tags belong to the whole zone, so they say which environment they are of. Its cache rules have only
  # one owner: see config/edge.yml.
  def self.name_of(tag) = "#{Rails.env.first}-#{tag}"

  def purge(tags) = change("purge_cache", {tags: tags.map { self.class.name_of it }}, method: "POST")

  # For what has an address of its own and no tag, such as a picture. At most 100 of them.
  def purge_addresses(addresses) = change("purge_cache", {files: addresses}, method: "POST")

  # The application's own key can only purge.
  def change(path, body, method: "PATCH", token: ServiceKeys[:cloudflare_api_token])
    request = Net::HTTPGenericRequest.new(method, true, true, URI("#{ZONES}/#{ServiceKeys[:cloudflare_zone_id]}/#{path}"),
      "Authorization" => "Bearer #{token}", "Content-Type" => "application/json")
    request.body = body.to_json
    exchange request
  end

  private

  # Nothing that is sent here is about a person.
  def explain(response)
    case JSON.parse(response.body, symbolize_names: true)
    in {errors: [Hash, *] => errors} then errors.map { it.values_at(:code, :message).join(" ") }.join(", ")
    else nil
    end
  rescue JSON::ParserError
    nil
  end
end
