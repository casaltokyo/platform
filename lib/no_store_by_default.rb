# The last word on what may be stored. An error page or a refused host never passes
# through a controller that could forbid it, and Cloudflare stores some answers that say nothing.
class NoStoreByDefault
  STORABLE = [200, 206, 304]

  def initialize(app)
    @app = app
  end

  def call(env)
    # Before the router, which takes repeated slashes out of the path.
    two_addresses = two_addresses?(env) || port?(env)
    status, headers, body = @app.call(env)
    headers["cache-control"] = "no-store" if two_addresses || !storable?(status, headers)
    [status, headers, body]
  end

  private

  # Cloudflare stores a page by its cleaned address and asks here with the one that was typed, and the two
  # sides do not clean alike. /404.html%2Fx/.. would put the error page in the place of the home page, and
  # /%6Aa, which the router does not take for /ja, the Catalan page in the place of the Japanese one. No address
  # of ours needs an encoded letter, sign or slash of ASCII. Those of other alphabets begin with %C or higher.
  def two_addresses?(env) = env["PATH_INFO"].match?(%r{%[0-7]|\\|//|/\.{1,2}(/|\z)})

  # A visitor can write one, and it goes into the links of the page, while Cloudflare may leave it out of the
  # address that it stores the page by. Browsers write none for the usual port.
  def port?(env) = env["HTTP_HOST"]&.match?(/:\d*\z/)

  def storable?(status, headers)
    # It confirms a copy, whose header was decided when it was sent.
    return true if status == 304 && !headers.key?("cache-control")

    STORABLE.include?(status) && headers["cache-control"].to_s.split(/,\s*/).include?("public") && !headers.key?("set-cookie")
  end
end
