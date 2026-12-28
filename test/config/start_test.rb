require "test_helper"
require "open3"

# Starts the application as production does, in a process and with databases of its own.
class StartTest < ActiveSupport::TestCase
  setup { @folder = Dir.mktmpdir }
  teardown { FileUtils.rm_rf @folder }

  test "production refuses to start when a part is on and its key has disappeared" do
    output, status = production <<~RUBY
      ActiveRecord::Tasks::DatabaseTasks.prepare_all
      Rails.application.load_server
      puts "starts with every part off"
      Part.insert({id: "1", name: "card_payments", switched_on_at: Time.current})
      puts "the console works"
      Rails.application.load_server
      puts "starts without the key"
    RUBY

    assert_not_predicate status, :success?
    assert_includes output, "starts with every part off"
    assert_includes output, "the console works"
    assert_includes output, "card_payments (stripe_publishable_key, stripe_secret_key, stripe_webhook_secret)"
    assert_not_includes output, "starts without the key"
  end

  test "production loads without a database" do
    output, status = production "puts Rails.application.routes.url_helpers.gestio_parts_path, Rails.configuration.x.mail_allow_list.inspect, Rails.configuration.action_dispatch.x_sendfile_header", "MAIL_ALLOW_LIST" => "Anna@example.com, @example.org"

    assert_predicate status, :success?, output
    assert_includes output, "/gestio/parts"
    assert_includes output, "X-Sendfile"
    assert_includes output, '["anna@example.com", "@example.org"]'
  end

  # The image has none of the gems for development and tests, and the server loads every file when it starts.
  test "every file loads with the gems of the server alone" do
    output, status = production "Rails.application.eager_load!", "BUNDLE_WITHOUT" => "development:test"
    assert_predicate status, :success?, output
  end

  private

  def production(script, **variables)
    databases = {"DATABASE_URL" => "main", "CACHE_DATABASE_URL" => "cache", "QUEUE_DATABASE_URL" => "queue"}
    environment = databases.transform_values { "sqlite3:#{@folder}/#{it}.sqlite3" }
      .merge("APP_HOSTS" => "example.com", "RAILS_ENV" => "production", "SECRET_KEY_BASE_DUMMY" => "1", **variables)
    Open3.capture2e environment, "bin/rails", "runner", "Rails.application.credentials = {}\n#{script}", chdir: Rails.root.to_s
  end
end
