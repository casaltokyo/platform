ENV["RAILS_ENV"] ||= "test"
# The clock of the server, whatever the one of this computer is. Active Model reads a time by it, and Active Record by Time.zone.
ENV["TZ"] = "UTC"
require_relative "../config/environment"
require_relative "fixture_uuids"
require "rails/test_help"
require_relative "fixture_files"
require_relative "support/outside_services"
require_relative "support/signing_in"

class ActiveSupport::TestCase
  include OutsideServices

  # The first test of a process loads the fixtures, and the picture among them asks for a copy of a file whose row
  # the fixtures then take away.
  setup { clear_enqueued_jobs if respond_to?(:clear_enqueued_jobs, true) }

  parallelize workers: :number_of_processors

  fixtures FixtureFiles.sets(tables: ActiveRecord::Base.connection.tables)
end
