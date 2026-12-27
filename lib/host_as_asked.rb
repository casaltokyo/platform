# Rails believes X-Forwarded-Host before Host, and anybody can write it. Cloudflare stores a page by Host alone,
# so a page made for another host of the site, with its noindex or its links, would be stored in the place of
# the right one. The proxies in front leave Host as the visitor asked.
class HostAsAsked
  def initialize(app)
    @app = app
  end

  def call(env)
    env.delete "HTTP_X_FORWARDED_HOST"
    @app.call(env)
  end
end
