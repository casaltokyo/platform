# The last word on what may be stored. An error page or a refused host never passes
# through a controller that could forbid it, and Cloudflare stores some answers that say nothing.
class NoStoreByDefault
  STORABLE = [200, 206, 304]

  def initialize(app)
    @app = app
  end

  def call(env)
    status, headers, body = @app.call(env)
    headers["cache-control"] = "no-store" if two_addresses?(env) || !storable?(status, headers)
    [status, headers, body]
  end

  private

  # Cloudflare stores a page by its cleaned address and asks here with the one that was typed, and the two
  # sides do not clean alike: only the server of files takes %2F for a slash. /404.html%2Fx/.. would put the
  # error page in the place of the home page.
  def two_addresses?(env) = env["PATH_INFO"].match?(%r{%2f|%5c|\\|//|/(\.|%2e){1,2}(/|\z)}i)

  def storable?(status, headers)
    # It confirms a copy, whose header was decided when it was sent.
    return true if status == 304 && !headers.key?("cache-control")

    STORABLE.include?(status) && headers["cache-control"].to_s.split(/,\s*/).include?("public") && !headers.key?("set-cookie")
  end
end
