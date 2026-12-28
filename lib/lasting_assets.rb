# Rails gives every file of public/ the same header. Those of /assets have their content in the name, so
# a copy of one is never old. The others keep the short time of config.public_file_server.headers.
class LastingAssets
  NAMED_BY_CONTENT = %r{\A/assets/.*-\h{8}\.[^/]+\z}

  def initialize(app)
    @app = app
  end

  def call(env)
    @app.call(env).tap do |_, headers, _|
      headers["cache-control"] = "public, max-age=#{1.year.to_i}, immutable" if env["PATH_INFO"].match?(NAMED_BY_CONTENT) && headers.key?("cache-control")
    end
  end
end
