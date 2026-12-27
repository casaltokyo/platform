require "test_helper"
require "open3"

# Runs the script with stand-ins for Rails and Thruster, and a storage folder of the test's own in
# place of the container's.
class DockerEntrypointTest < ActiveSupport::TestCase
  STORAGE = "/rails/storage"
  SERVER = %w[./bin/thrust ./bin/rails server]
  REFUSAL = "There is no database"

  setup do
    @root = Pathname(Dir.mktmpdir)
    @root.join("bin").mkdir
    @root.join("storage").mkdir
    @database = @root.join("storage/production.sqlite3")

    script = Rails.root.join("bin/docker-entrypoint").read
    assert_includes script, STORAGE
    install "docker-entrypoint", script.gsub(STORAGE, @root.join("storage").to_s)
    install "rails", "#!/bin/bash\necho \"rails $*\"\n"
    install "thrust", "#!/bin/bash\necho \"thrust $*\"\n"
  end

  teardown { @root.rmtree }

  test "the server does not start without a database, and none is created" do
    [SERVER, [*SERVER, "--port", "80"], %w[bundle exec rails server]].each do |command|
      output, status = start(*command)

      assert_equal 1, status.exitstatus
      assert_includes output, REFUSAL
      assert_not_includes output, "db:prepare"
      assert_not @database.exist?
    end
  end

  test "the server does not start with an empty file" do
    @database.write ""
    output, status = start(*SERVER)

    assert_equal 1, status.exitstatus
    assert_includes output, REFUSAL
  end

  test "a database that cannot be read stops the server, and is not called missing" do
    @database.write "not a database, and long enough for SQLite to look at its header" * 20
    output, status = start(*SERVER)

    assert_not_predicate status, :success?
    assert_includes output, "file is not a database"
    assert_not_includes output, REFUSAL
    assert_not_includes output, "db:prepare"
  end

  test "the image starts the server with the command the script looks for" do
    assert_includes Rails.root.join("Dockerfile").read, "CMD #{SERVER}\n"
  end

  test "with a database it migrates and starts" do
    SQLite3::Database.new(@database.to_s) { it.execute_batch "pragma journal_mode = wal; create table activities (id text)" }
    output, status = start(*SERVER)

    assert_predicate status, :success?
    assert_equal ["rails db:prepare", "thrust ./bin/rails server"], output.lines(chomp: true)
  end

  test "another command runs without a database" do
    output, status = start("./bin/rails", "db:prepare")

    assert_predicate status, :success?
    assert_equal "rails db:prepare", output.chomp
  end

  private

  def install(name, content)
    @root.join("bin", name).write content
    @root.join("bin", name).chmod 0o755
  end

  def start(*) = Open3.capture2e("bin/docker-entrypoint", *, chdir: @root.to_s)
end
