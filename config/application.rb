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
    config.autoload_lib ignore: %w[assets tasks]

    config.i18n.available_locales = %i[ca ja]
    config.i18n.default_locale = :ca
    config.time_zone = "Tokyo"
  end
end
