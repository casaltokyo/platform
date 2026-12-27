threads_count = ENV.fetch("RAILS_MAX_THREADS", 3)
threads threads_count, threads_count

port ENV.fetch("PORT", 3000)

plugin :tmp_restart

# Threads and not processes: each fork is one more copy of the application in memory.
if ENV["SOLID_QUEUE_IN_PUMA"]
  plugin :solid_queue
  solid_queue_mode :async
end

pidfile ENV["PIDFILE"] if ENV["PIDFILE"]

if ENV["PROMETHEUS_EXPORTER_HOST"]
  after_booted do
    require "prometheus_exporter"
    require "prometheus_exporter/instrumentation"

    PrometheusExporter::Instrumentation::Puma.start
    PrometheusExporter::Instrumentation::Process.start type: "web"
  end
end
