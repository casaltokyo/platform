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

module Casal
  class Application < Rails::Application
    config.load_defaults 8.1
    config.autoload_lib ignore: %w[assets request_metrics.rb tasks]

    config.i18n.available_locales = %i[ca ja]
    config.i18n.default_locale = :ca
    config.time_zone = "Tokyo"

    # Its addresses give a file to anybody who has the link, and files here are private by default.
    config.active_storage.draw_routes = false

    # Not :uuid. SQLite has no such type, and Rails would leave every table out of db/schema.rb.
    config.generators { |g| g.orm :active_record, primary_key_type: :string }
  end
end
