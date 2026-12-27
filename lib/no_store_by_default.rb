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

  # Cloudflare takes %2F for a letter and the server of files takes it for a slash. The answer could be
  # stored as that of another page.
  def two_addresses?(env) = env["PATH_INFO"].match?(/%2f/i)

  def storable?(status, headers)
    # It confirms a copy, whose header was decided when it was sent.
    return true if status == 304 && !headers.key?("cache-control")

    STORABLE.include?(status) && headers["cache-control"].to_s.split(/,\s*/).include?("public") && !headers.key?("set-cookie")
  end
end
