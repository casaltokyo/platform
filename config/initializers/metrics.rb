# The exporter is a container of its own, so that a new version can start beside the old one.
if ENV["PROMETHEUS_EXPORTER_HOST"]
  require "request_metrics"

  Rails.application.middleware.unshift RequestMetrics
end
