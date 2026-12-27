# The last word on what may be stored. An error page, a redirect or a refused host never passes
# through a controller that could forbid it, and Cloudflare stores some answers that say nothing.
class NoStoreByDefault
  STORABLE = [200, 206, 304]

  def initialize(app)
    @app = app
  end

  def call(env)
    status, headers, body = @app.call(env)
    headers["cache-control"] = "no-store" unless storable? status, headers
    [status, headers, body]
  end

  private

  def storable?(status, headers)
    STORABLE.include?(status) && headers["cache-control"].to_s.split(/,\s*/).include?("public") && !headers.key?("set-cookie")
  end
end
