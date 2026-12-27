require "prometheus_exporter"
require "prometheus_exporter/middleware"

# The health check arrives every few seconds, and would hide the visitors in every figure.
class RequestMetrics < PrometheusExporter::Middleware
  def call(env)
    (env["PATH_INFO"] == "/up") ? @app.call(env) : super
  end
end
