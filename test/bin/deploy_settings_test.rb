require "test_helper"
require "open3"

# Runs the script with a stand-in for `gh`, which writes down its arguments and what it is given.
class DeploySettingsTest < ActiveSupport::TestCase
  NAMES = %w[deploy first_boot].flat_map { Rails.root.join(".github/workflows/#{it}.yml").read.scan(/secrets\.(\w+)/) }.flatten.uniq
  KEY = "-----BEGIN KEY-----\nabc\n-----END KEY-----"

  setup do
    @folder = Pathname(Dir.mktmpdir)
    @folder.join("key").write "#{KEY}\n"
    @folder.join("gh").write <<~BASH, perm: 0o755
      #!/bin/bash
      echo "$*" >> #{@folder}/arguments
      cat > #{@folder}/given-$3
      [ "$3" != "$REFUSE" ] || { echo "HTTP 403"; exit 1; }
    BASH
    @values = NAMES.index_with { "value-of-#{it}" }.merge("SSH_PRIVATE_KEY" => "file:#{@folder}/key", "DEPLOY_HOST_KEY" => "ssh-ed25519 AAAA==")
  end

  teardown { @folder.rmtree }

  test "every value goes to the environment through standard input, and none is an argument or printed" do
    output, status = run_script settings

    assert_predicate status, :success?, output
    assert_operator NAMES.size, :>, 10
    assert_equal NAMES.map { "secret set #{it} --env production" }.sort, @folder.join("arguments").readlines(chomp: true).sort
    assert_equal "ssh-ed25519 AAAA==", given("DEPLOY_HOST_KEY")
    assert_equal KEY, given("SSH_PRIVATE_KEY")
    assert_nothing_shown output
  end

  test "a check sends nothing" do
    output, status = run_script "--check", settings

    assert_predicate status, :success?, output
    assert_includes output, "#{NAMES.size} names"
    assert_nothing_sent
  end

  test "the key for Cloudflare's settings can come later" do
    output, status = run_script "--check", settings(@values.except("CLOUDFLARE_DEPLOY_TOKEN"))

    assert_predicate status, :success?, output
    assert_includes output, "works without: CLOUDFLARE_DEPLOY_TOKEN"
  end

  test "a missing, empty, unknown or repeated name is named, and nothing is sent" do
    {
      @values.except("METRICS_BIND_IP") => "Missing: METRICS_BIND_IP",
      @values.merge("METRICS_BIND_IP" => " ") => "Empty: METRICS_BIND_IP",
      @values.merge("METRICS_BIND_I" => "value-of-x") => "Unknown to the workflows: METRICS_BIND_I"
    }.each { |values, problem| assert_refused problem, settings(values) }

    @folder.join("twice").write "#{settings.read}DEPLOY_HOST=value-of-x\n"
    assert_refused "More than once: DEPLOY_HOST", @folder.join("twice")
  end

  test "a line that is not a name and a value is told by its number, and quotes are refused" do
    {"value-of-x" => "Line 2 is not", "deploy_host=value-of-x" => "Line 2 is not", "DEPLOY_HOST=\"value-of-x\"" => "Line 2: the quotes"}.each do |line, problem|
      @folder.join("wrong").write "# A comment\n#{line}\n"
      assert_refused problem, @folder.join("wrong")
    end
  end

  test "a file inside the repository is refused" do
    assert_refused "outside the repository", Rails.root.join("README.md")
  end

  test "when GitHub refuses one, it says which" do
    output, status = run_script settings, "REFUSE" => "DEPLOY_HOST"

    assert_not_predicate status, :success?
    assert_includes output, "GitHub did not take DEPLOY_HOST"
    assert_not_includes output, "GitHub has the"
  end

  test "a command gets the values of the deploy, and not the key of the server" do
    output, status = run_script settings, "--", "ruby", "-e", "puts ENV['DEPLOY_HOST'], ENV['SSH_PRIVATE_KEY'].inspect"

    assert_predicate status, :success?, output
    assert_equal "value-of-DEPLOY_HOST\nnil\n", output
    assert_nothing_sent
  end

  test "a command runs also when the key of the server is not here any more" do
    [@values.except("SSH_PRIVATE_KEY"), @values.merge("SSH_PRIVATE_KEY" => "file:#{@folder}/gone")].each do |values|
      output, status = run_script settings(values), "--", "ruby", "-e", "puts ENV['DEPLOY_HOST']"

      assert_predicate status, :success?, output
      assert_equal "value-of-DEPLOY_HOST\n", output
    end

    assert_refused "Missing: SSH_PRIVATE_KEY", settings(@values.except("SSH_PRIVATE_KEY"))
  end

  test "anything else shows how it is used" do
    [[], ["--check"], ["--send", settings], [settings, "x"], [settings, "--"]].each do |arguments|
      output, status = run_script(*arguments)

      assert_not_predicate status, :success?
      assert_includes output, "NAME=value"
    end
    assert_nothing_sent
  end

  private

  def settings(values = @values)
    @folder.join("settings").tap { |file| file.write "# A comment\n\n" + values.map { |name, value| "#{name}=#{value}\n" }.join }
  end

  def run_script(*arguments, **variables)
    environment = {"PATH" => "#{@folder}:#{ENV["PATH"]}", "SSH_PRIVATE_KEY" => nil}.merge(variables.transform_keys(&:to_s))
    Open3.capture2e environment, Rails.root.join("bin/deploy_settings").to_s, *arguments.map(&:to_s)
  end

  def given(name) = @folder.join("given-#{name}").read

  def assert_refused(problem, file)
    output, status = run_script file

    assert_not_predicate status, :success?
    assert_includes output, problem
    assert_nothing_shown output
    assert_nothing_sent
  end

  def assert_nothing_sent = assert_not(@folder.join("arguments").exist?)
  def assert_nothing_shown(output) = assert_no_match(/value-of|AAAA|abc/, output)
end
