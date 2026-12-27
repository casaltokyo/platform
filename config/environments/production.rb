require "active_support/core_ext/integer/time"

Rails.application.configure do
  config.enable_reloading = false
  config.eager_load = true
  config.consider_all_requests_local = false
  config.action_controller.perform_caching = true
  config.public_file_server.headers = {"cache-control" => "public, max-age=#{1.year.to_i}"}
  config.active_storage.service = :local
  # Thruster offers it too, but Rack no longer believes the header that says so.
  config.action_dispatch.x_sendfile_header = "X-Sendfile"

  # Visitors arrive over HTTPS at a proxy, which talks to the application over HTTP.
  config.assume_ssl = true
  config.force_ssl = true

  config.log_tags = [:request_id]
  config.logger = ActiveSupport::TaggedLogging.logger($stdout)
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "info")
  config.silence_healthcheck_path = "/up"
  config.active_support.report_deprecations = false
  config.cache_store = :solid_cache_store
  config.active_job.queue_adapter = :solid_queue
  config.solid_queue.connects_to = {database: {writing: :queue}}

  config.x.live_services = true

  # The addresses the platform answers at, the platform's own first.
  config.hosts = config.x.site_hosts = ENV.fetch("APP_HOSTS").split(",")
  config.host_authorization = {exclude: ->(request) { request.path == "/up" }}
  config.action_mailer.default_url_options = {host: config.hosts.first, protocol: "https"}
  config.x.passkeys.domain = "casal.tokyo"
  config.x.passkeys.origins = config.hosts.map { "https://#{it}" }

  config.active_record.dump_schema_after_migration = false
  config.active_record.attributes_for_inspect = [:id]
end
