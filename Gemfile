source "https://rubygems.org"

gem "rails"

# Database, cache and jobs, each in a SQLite file of its own.
gem "solid_cache"
gem "solid_queue"
gem "sqlite3"

# Browser side. There is no Node build.
gem "importmap-rails"
gem "propshaft"
gem "stimulus-rails"
gem "tailwindcss-rails"
gem "turbo-rails"

gem "lexxy"

# Picture sizes. image_processing does not bring its libvips binding along.
gem "image_processing"
gem "ruby-vips"

# Catalan and Japanese dates, counts and error messages.
gem "rails-i18n"

# The calendar that people subscribe to.
gem "icalendar"

# The confirmation of a payment, as a PDF.
gem "prawn", require: false
# prawn 2.4 asks for it without saying so, and Ruby does not bring it along.
gem "matrix", require: false

# The guest list, for Excel and Google Sheets.
gem "caxlsx", require: false

# Outside services. aws-sigv4 signs the requests to R2, which speaks the language of S3.
gem "aws-sigv4"
gem "postmark"
gem "stripe"

# Passkeys. Older versions let in addresses that only resemble ours.
gem "webauthn", ">= 3.5.2"

# Server and deploy.
gem "bootsnap", require: false
gem "kamal", require: false
# Only the parts that a deployed server uses are loaded, in config/initializers/metrics.rb.
gem "prometheus_exporter", require: false
gem "puma"
gem "thruster", require: false

group :development, :test do
  gem "brakeman", require: false
  gem "bundler-audit", require: false
  gem "debug", require: "debug/prelude"
  gem "herb", require: false
  # Drives Chrome in the browser tests, and for the pictures of launch:captures.
  gem "selenium-webdriver"
  gem "standard", require: false
  gem "standard-rails", require: false
end

group :development do
  gem "web-console"
end

group :test do
  gem "capybara"
  # Reads the text of the PDFs back.
  gem "pdf-reader", require: false
  # No test reaches a real service: a call without a prepared answer fails.
  gem "webmock"
end
