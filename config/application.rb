require_relative "boot"

require "rails"
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "active_storage/engine"
require "action_controller/railtie"
require "action_mailer/railtie"
require "action_text/engine"
require "action_view/railtie"
require "rails/test_unit/railtie"

Bundler.require(*Rails.groups)

require_relative "../lib/host_as_asked"
require_relative "../lib/no_store_by_default"

module Casal
  class Application < Rails::Application
    config.load_defaults 8.1
    config.autoload_lib ignore: %w[active_storage assets host_as_asked.rb no_store_by_default.rb part_routes.rb request_metrics.rb tasks]

    config.i18n.available_locales = %i[ca ja]
    config.i18n.default_locale = :ca
    config.time_zone = "Tokyo"

    # Its addresses give a file to anybody who has the link, and files here are private by default.
    config.active_storage.draw_routes = false

    config.middleware.insert_before 0, NoStoreByDefault
    config.middleware.insert_before 0, HostAsAsked

    # Set, because a name in config.x that nobody has set is an empty object, which counts as true.
    config.x.live_services = false

    config.x.site_hosts = []

    # Who can get mail while the public site is not open, and always outside the server: addresses,
    # or @ and a domain for everybody there.
    config.x.mail_allow_list = ENV.fetch("MAIL_ALLOW_LIST", "@example.com").downcase.split(/[\s,]+/)

    # The server has keys of its own in the credentials. These protect nothing: the data here is invented.
    if Rails.env.local?
      config.active_record.encryption.primary_key = "not a secret, for invented data"
      config.active_record.encryption.key_derivation_salt = "not a secret, for invented data"
    end

    # Not :uuid. SQLite has no such type, and Rails would leave every table out of db/schema.rb.
    config.generators { |g| g.orm :active_record, primary_key_type: :string }
  end
end
