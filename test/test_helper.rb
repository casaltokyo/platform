ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require_relative "fixture_uuids"
require "rails/test_help"
require_relative "fixture_files"
require_relative "support/outside_services"
require_relative "support/signing_in"

class ActiveSupport::TestCase
  include OutsideServices

  parallelize workers: :number_of_processors

  fixtures FixtureFiles.sets(tables: ActiveRecord::Base.connection.tables)
end
