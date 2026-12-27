require "test_helper"
require "active_support/encrypted_configuration"
require "net/ssh"
require "open3"

# Runs the step that creates the database, with a stand-in for the server that says what it holds.
class FirstBootTest < ActiveSupport::TestCase
  STEP = "Create or restore the database, unless it exists"
  TITLES = "level  min_txid  max_txid"
  # As GitHub runs `shell: bash`.
  SHELL = %w[bash --noprofile --norc -eo pipefail -c]

  test "a database that exists is left alone" do
    output, status, commands = create_database(tables: "12")

    assert_predicate status, :success?, output
    assert_not_includes commands, "db:prepare"
  end

  test "the first database is created" do
    output, status, commands = create_database(tables: "0", copies: TITLES, no_database: "create")

    assert_predicate status, :success?, output
    assert_includes commands, "db:prepare"
  end

  test "a missing database that has copies is not replaced by an empty one" do
    output, status, commands = create_database(tables: "0", copies: "#{TITLES}\n0  1  1", no_database: "create")

    assert_equal 1, status.exitstatus
    assert_includes output, "Choose restore"
    assert_not_includes commands, "db:prepare"
  end

  test "a missing database is restored from its copies" do
    output, status, commands = create_database(tables: "0", copies: "#{TITLES}\n0  1  1", no_database: "restore")

    assert_predicate status, :success?, output
    assert_match(/restore .*-o \/rails\/storage\/restored\.sqlite3.*docker stop$.*bash -s$/m, commands)
    assert_not_includes commands, "db:prepare"
  end

  test "a restore without a list of copies does nothing" do
    [TITLES, "no such folder\nat all"].each do |copies|
      _, status, commands = create_database(tables: "0", copies:, no_database: "restore")

      assert_equal 1, status.exitstatus
      assert_no_match(/restored|db:prepare/, commands)
    end
  end

  test "without copies, a person says that there never was a database" do
    output, status, commands = create_database(tables: "0", copies: TITLES)

    assert_equal 1, status.exitstatus
    assert_includes output, "Choose create if there never was one"
    assert_not_includes commands, "db:prepare"
  end

  test "only the key that opens the credentials lets the deploy go on" do
    Dir.mktmpdir do |folder|
      key, file = ActiveSupport::EncryptedConfiguration.generate_key, File.join(folder, "key")
      File.write file, key
      FileUtils.mkdir File.join(folder, "config")
      ActiveSupport::EncryptedConfiguration.new(config_path: File.join(folder, "config/credentials.yml.enc"), key_path: file, env_key: "NONE", raise_if_missing_key: true)
        .write "secret_key_base: abc\n"

      output, status = check_key(key, folder)
      assert_predicate status, :success?, output

      ["0" * 32, "short", ""].each do |wrong|
        output, status = check_key(wrong, folder)
        assert_equal 1, status.exitstatus
        assert_equal "::error::RAILS_MASTER_KEY does not open config/credentials.yml.enc, or secret_key_base is not in it\n", output
      end
    end
  end

  test "an old run that is repeated does not go over a newer version" do
    steps = YAML.load_file(Rails.root.join(".github/workflows/first_boot.yml")).dig("jobs", "first_boot", "steps")
    check = steps.find { it["name"] == "Check that main has nothing newer" }
    assert_operator steps.index(check), :<, steps.index { it["uses"].to_s.start_with? "actions/checkout" }

    {"abc" => 0, "def" => 1}.each do |newest, exit_status|
      Dir.mktmpdir do |folder|
        File.write File.join(folder, "gh"), "#!/bin/bash\necho #{newest}\n", perm: 0o755
        _, status = Open3.capture2e({"PATH" => "#{folder}:#{ENV["PATH"]}", "GITHUB_REPOSITORY" => "a/b", "GITHUB_SHA" => "abc"}, *SHELL, check["run"])
        assert_equal exit_status, status.exitstatus
      end
    end
  end

  test "each address is hidden in the log before anything can print it" do
    steps = YAML.load_file(Rails.root.join(".github/actions/reach_server/action.yml")).dig("runs", "steps")
    assert_equal "Hide each address", steps.first["name"]

    output, = Open3.capture2e({"APP_HOSTS" => "one.example.com,two.example.com", "LITESTREAM_SFTP_HOST" => "copies.example.com:22"}, *SHELL, steps.first["run"])
    assert_equal %w[one two copies].map { "::add-mask::#{it}.example.com" }, output.lines(chomp: true)
  end

  test "SSH finds the key of the server on the usual port and on another one" do
    {"22" => "server.example.com", "2222" => "[server.example.com]:2222"}.each do |port, name|
      Dir.mktmpdir do |home|
        env = {"HOME" => home, "DEPLOY_HOST" => "server.example.com", "DEPLOY_SSH_PORT" => port, "DEPLOY_HOST_KEY" => "ssh-ed25519 AAAA"}
        assert system(env, *SHELL, script("Tell SSH which server to trust", "reach_server"))
        assert_includes File.readlines(File.join(home, ".ssh/known_hosts"), chomp: true), "#{name} ssh-ed25519 AAAA"

        # Kamal connects to the address, and the steps of the first start to the name `server`.
        settings = File.join(home, ".ssh/config")
        %w[server server.example.com].each do |host|
          options = Net::SSH::Config.for(host, [settings])
          assert_equal ["server.example.com", port.to_i, :always], options.values_at(:host_name, :port, :verify_host_key)
        end
      end
    end
  end

  test "an answer that is not an empty list of copies creates nothing" do
    [" ", "no such folder"].each do |copies|
      _, status, commands = create_database(tables: "0", copies:, no_database: "create")

      assert_equal 1, status.exitstatus
      assert_not_includes commands, "db:prepare"
    end
  end

  test "a server that does not answer creates nothing" do
    [{tables: ""}, {tables: "0", copies: ""}].each do |answers|
      _, status, commands = create_database(**answers, no_database: "create")

      assert_not_predicate status, :success?
      assert_not_includes commands, "db:prepare"
    end
  end

  private

  def check_key(key, folder)
    Open3.capture2e({"RAILS_MASTER_KEY" => key, "BUNDLE_GEMFILE" => Rails.root.join("Gemfile").to_s}, *SHELL,
      script("Check that the key opens the credentials", "reach_server"), chdir: folder)
  end

  # An empty answer stands for a command that failed.
  def create_database(tables:, copies: "", no_database: "stop")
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
      output, status = Open3.capture2e(settings.merge("NO_DATABASE" => no_database, "PATH" => "#{folder}:#{ENV["PATH"]}"), *SHELL, script(STEP), chdir: Rails.root.to_s)
      [output, status, File.read(log)]
    end
  end

  def script(name, action = "first_boot")
    YAML.load_file(Rails.root.join(".github/actions/#{action}/action.yml")).dig("runs", "steps").find { it["name"] == name }.fetch("run")
  end

  def settings = YAML.load_file(Rails.root.join(".github/workflows/first_boot.yml")).dig("jobs", "first_boot", "env").keys.index_with("x")
end
