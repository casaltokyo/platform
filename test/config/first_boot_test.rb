require "test_helper"
require "open3"

# Runs the step that creates the database, with a stand-in for the server that says what it holds.
class FirstBootTest < ActiveSupport::TestCase
  STEP = "Create the database, unless it exists or has copies"
  TITLES = "level  min_txid  max_txid"

  test "a database that exists is left alone" do
    output, status, commands = create_database(tables: "12")

    assert_predicate status, :success?, output
    assert_not_includes commands, "db:prepare"
  end

  test "the first database is created" do
    output, status, commands = create_database(tables: "0", copies: TITLES)

    assert_predicate status, :success?, output
    assert_includes commands, "db:prepare"
  end

  test "a missing database that has copies is not replaced by an empty one" do
    output, status, commands = create_database(tables: "0", copies: "#{TITLES}\n0  1  1")

    assert_equal 1, status.exitstatus
    assert_includes output, "Restore them first"
    assert_not_includes commands, "db:prepare"
  end

  test "an answer that is not an empty list of copies creates nothing" do
    [" ", "no such folder"].each do |copies|
      _, status, commands = create_database(tables: "0", copies:)

      assert_equal 1, status.exitstatus
      assert_not_includes commands, "db:prepare"
    end
  end

  test "a server that does not answer creates nothing" do
    [{tables: ""}, {tables: "0", copies: ""}].each do |answers|
      _, status, commands = create_database(**answers)

      assert_not_predicate status, :success?
      assert_not_includes commands, "db:prepare"
    end
  end

  private

  # An empty answer stands for a command that failed.
  def create_database(tables:, copies: "")
    Dir.mktmpdir do |folder|
      log = File.join(folder, "log")
      File.write File.join(folder, "ssh"), <<~BASH, perm: 0o755
        #!/bin/bash
        echo "$*" >> #{log}
        case "$*" in
          *sqlite_schema*) answer='#{tables}' ;;
          *ltx*) cat > /dev/null; answer='#{copies}' ;;
          *) cat > /dev/null; exit 0 ;;
        esac
        [ -n "$answer" ] && echo "$answer"
      BASH
      output, status = Open3.capture2e(settings.merge("PATH" => "#{folder}:#{ENV["PATH"]}"), "bash", "-e", "-c", script, chdir: Rails.root.to_s)
      [output, status, File.read(log)]
    end
  end

  def workflow = @_workflow ||= YAML.load_file(Rails.root.join(".github/workflows/first_boot.yml")).dig("jobs", "first_boot")

  def script = workflow["steps"].find { it["name"] == STEP }.fetch("run")

  def settings = workflow["env"].keys.index_with("x").merge("GITHUB_SHA" => "x")
end
