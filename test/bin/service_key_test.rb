require "test_helper"
require "open3"
require "pty"

# Runs the script in a copy of the application that has a master key and credentials of its own.
class ServiceKeyTest < ActiveSupport::TestCase
  CREDENTIALS = <<~YAML
    # What signs the cookies
    secret_key_base: abc # keep

    # Mail
    postmark_api_token: old-token
    google_service_account: |
      {

        "old": 1
      }

    # The end
    r2_bucket: photos
  YAML

  setup do
    @folder = Pathname(Dir.mktmpdir).realpath
    %w[bin config].each { @folder.join(it).mkpath }
    FileUtils.cp Rails.root.join("bin/service_key"), @folder.join("bin")
    %w[Gemfile Gemfile.lock .ruby-version config.ru app lib].each { @folder.join(it).make_symlink Rails.root.join(it) }
    Rails.root.join("config").children.reject { it.basename.to_s.match? "credentials|key" }.each { FileUtils.cp_r it, @folder.join("config") }

    @folder.join("config/master.key").write ActiveSupport::EncryptedFile.generate_key
    credentials.write CREDENTIALS
  end

  teardown { @folder.rmtree }

  test "it asks for each key without showing it, and keeps everything else" do
    output, status = in_terminal %w[postmark_api_token stripe_secret_key], "  new-secret \n", "it's: #\"secret\"\n"

    assert_predicate status, :success?, output
    assert_includes output, "postmark_api_token is there already. This replaces it."
    assert_not_includes output, "stripe_secret_key is there already"
    assert_includes output, "stripe_secret_key is in."
    assert_no_match(/secret"|new-secret|old-token/, output)

    assert_equal CREDENTIALS.sub("old-token", "new-secret"), credentials.read.lines[..-2].join
    assert_equal "it's: #\"secret\"", keys["stripe_secret_key"]
    assert_nothing_plain "new-secret"
  end

  test "a key of several lines comes from a file" do
    json = "{\n  \"private_key\": \"-----BEGIN-----\\nabc\\n\"\n}"
    @folder.join("account.json").write "#{json}\n"

    output, status = run_script "google_service_account=file:#{@folder}/account.json"

    assert_predicate status, :success?, output
    assert_equal json, keys["google_service_account"]
    assert_equal "photos", keys["r2_bucket"]
    assert_includes credentials.read, "\n# The end\n"
    assert_not_includes output, "BEGIN"
  end

  test "a paste of several lines, or one that the terminal cuts, is refused, and its other lines go nowhere" do
    ["{\n\"secret\": 1\n}\n", "{\n\"secret\": 1", "secret\"" * 600 + "\n"].each do |paste|
      output, status = in_terminal %w[google_service_account stripe_secret_key], paste

      assert_not_predicate status, :success?
      assert_includes output, "google_service_account has several lines or is very long"
      assert_not_includes output, "secret\""
    end
    assert_equal CREDENTIALS, credentials.read
  end

  test "a key that is pasted before the question is not shown either" do
    PTY.spawn(environment, @folder.join("bin/service_key").to_s, "stripe_secret_key", chdir: @folder.to_s) do |screen, keyboard, pid|
      Timeout.timeout(30) { sleep 0.01 while screen.echo? }
      assert_not screen.wait_readable(0), "The question is there already"
      keyboard.write "early-secret\n"

      assert_equal "stripe_secret_key: \r\nstripe_secret_key is in.\r\n", rest_of(screen)
      assert_predicate Process.wait2(pid).last, :success?
    end
    assert_equal "early-secret", keys["stripe_secret_key"]
  end

  test "a key that is pasted before a refusal is not left for the shell" do
    command = "bin/service_key a-wrong-name; echo ended; head --lines 1"
    PTY.spawn(environment, "bash", "-c", command, chdir: @folder.to_s) do |screen, keyboard, pid|
      Timeout.timeout(30) { sleep 0.01 while screen.echo? }
      keyboard.write "early-secret\n"
      output = +""
      Timeout.timeout(30) { output << screen.readpartial(1000) until output.include? "ended" }
      keyboard.write "next\n"

      assert_not_includes rest_of(screen, output), "early-secret"
      assert_includes output, "next"
      Process.wait pid
    end
  end

  test "an empty key is refused" do
    output, status = in_terminal %w[postmark_api_token], "  \n"

    assert_not_predicate status, :success?
    assert_includes output, "The key of postmark_api_token is empty"
    assert_equal CREDENTIALS, credentials.read
  end

  test "what is wrong in the command is said before anything changes, without repeating it" do
    @folder.join("good").write "good-secret"
    good = "stripe_secret_key=file:#{@folder}/good"
    {
      "a-secret" => "Number 2 is not the name of a key",
      "secret_key_base" => "Number 2 is not the name of a key",
      "postmark_api_token=a-secret" => "Do not write the key of postmark_api_token",
      "postmark_api_token=file:/not/there" => "The file for postmark_api_token cannot be read"
    }.each do |wrong, problem|
      output, status = run_script good, wrong

      assert_not_predicate status, :success?
      assert_includes output, problem
      assert_not_includes output, "a-secret"
    end
    assert_equal CREDENTIALS, credentials.read
  end

  test "without a name it lists the keys and which are missing" do
    output, status = run_script

    assert_not_predicate status, :success?
    assert_match(/^  postmark_api_token$/, output)
    assert_match(/^  openrouter_api_key \(missing\)$/, output)
    assert_not_includes output, "secret_key_base"
  end

  test "without the right master key nothing changes" do
    before = @folder.join("config/credentials.yml.enc").read
    @folder.join("config/master.key").write ActiveSupport::EncryptedFile.generate_key
    assert_includes run_script("postmark_api_token").first, "does not open the credentials"

    @folder.join("config/master.key").delete
    assert_includes run_script("postmark_api_token").first, "config/master.key is missing"
    assert_equal before, @folder.join("config/credentials.yml.enc").read
  end

  test "without the credentials it does not begin new ones" do
    @folder.join("config/credentials.yml.enc").delete

    assert_includes run_script("postmark_api_token").first, "config/credentials.yml.enc is missing"
    assert_not @folder.join("config/credentials.yml.enc").exist?
  end

  private

  def environment = {"RAILS_ENV" => "test", "RAILS_MASTER_KEY" => nil}

  def run_script(*arguments) = Open3.capture2e(environment, @folder.join("bin/service_key").to_s, *arguments, chdir: @folder.to_s)

  # Each answer is given when the script has asked, as a person does.
  def in_terminal(names, *answers)
    output = +""
    PTY.spawn(environment, @folder.join("bin/service_key").to_s, *names, chdir: @folder.to_s) do |screen, keyboard, pid|
      names.zip(answers).each do |name, answer|
        next unless answer
        Timeout.timeout(30) { output << screen.readpartial(1000) until output.include? "#{name}: " }
        keyboard.write answer
      end
      output << rest_of(screen)
      return output, Process.wait2(pid).last
    end
  end

  # Linux ends the screen of a program that has ended with an error.
  def rest_of(screen, output = +"")
    Timeout.timeout(30) { loop { output << screen.readpartial(1000) } }
  rescue EOFError, Errno::EIO
    output
  end

  def credentials
    ActiveSupport::EncryptedConfiguration.new config_path: @folder.join("config/credentials.yml.enc"), key_path: @folder.join("config/master.key"), env_key: "NONE", raise_if_missing_key: true
  end

  def keys = YAML.load(credentials.read)

  def assert_nothing_plain(secret)
    files = @folder.glob("**/*", File::FNM_DOTMATCH).select { it.file? && !it.symlink? }
    assert_operator files.size, :>, 10
    assert_empty files.select { it.binread.include? secret }
  end
end
