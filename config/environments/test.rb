Rails.application.configure do
  config.enable_reloading = false
  config.eager_load = ENV["CI"].present?
  config.public_file_server.headers = {"cache-control" => "public, max-age=3600"}
  config.consider_all_requests_local = true
  config.cache_store = :null_store
  config.action_dispatch.show_exceptions = :rescuable
  config.action_controller.allow_forgery_protection = false
  config.active_storage.service = :test
  config.action_mailer.delivery_method = :test
  config.action_mailer.default_url_options = {host: "example.com"}
  config.x.passkeys.domain = "casal.localhost"
  # A browser test adds the port of its server.
  config.x.passkeys.origins = %w[http://nou.casal.localhost http://www.casal.localhost]
  config.active_record.encryption.encrypt_fixtures = true
  config.active_support.deprecation = :stderr
  # The same for everybody, whatever the shell says.
  config.x.mail_allow_list = ["@example.com"]
  config.i18n.raise_on_missing_translations = true
  config.action_controller.raise_on_missing_callback_actions = true
end
