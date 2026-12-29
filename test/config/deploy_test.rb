require "test_helper"
require "kamal"

# The repository is public, so what says where the application runs comes from the environment.
class DeployTest < ActiveSupport::TestCase
  FILE = Rails.root.join("config/deploy.yml")
  SETTINGS = {
    "APP_HOSTS" => "one.example.com,two.example.com",
    "DEPLOY_HOST" => "server.example.com",
    "DEPLOY_SSH_PORT" => "10001",
    "LITESTREAM_METRICS_PORT" => "10002",
    "LITESTREAM_REPLICA_ROOT" => "/copies",
    "LITESTREAM_SFTP_HOST" => "copies.example.com:10003",
    "LITESTREAM_SFTP_HOST_KEY" => "ssh-ed25519 KEY",
    "LITESTREAM_SFTP_USER" => "copier",
    "LITESTREAM_SSH_KEY_HOST_PATH" => "/keys/copies",
    "METRICS_BIND_IP" => "192.0.2.1",
    "METRICS_PORT" => "10004",
    "REGISTRY_PORT" => "10005"
  }
  # Paths and ports inside the containers, which say nothing about the server.
  INSIDE = %w[/etc/litestream.yml /etc/litestream/sftp_key /rails/public/assets /rails/storage /up]
  INSIDE_PORTS = %w[80 9093 9394]

  test "the rehearsal of a move starts only by hand, with no secret and on the same steps as a first start" do
    workflow = YAML.load_file(Rails.root.join(".github/workflows/move_rehearsal.yml"))
    # YAML reads the word "on" as true.
    assert_equal({"workflow_dispatch" => nil}, workflow.fetch(true))
    assert_equal({"contents" => "read"}, workflow["permissions"])
    assert_not_includes workflow.to_json, "secrets."

    steps = workflow.dig("jobs", "move_rehearsal", "steps")
    assert_equal [{"no_database" => "create"}, {"no_database" => "restore"}], steps.select { it["uses"] == "./.github/actions/first_boot" }.pluck("with")
    assert_empty SETTINGS.keys - workflow.dig("jobs", "move_rehearsal", "env").keys - %w[LITESTREAM_SFTP_HOST_KEY]
    steps.filter_map { it["run"] }.each { |script| assert system("bash", "-n", "-c", script), script }
  end

  setup do
    @environment = ENV.to_h
    ENV.update SETTINGS
  end

  teardown { ENV.replace @environment }

  test "Kamal accepts the file, and every place comes from the environment" do
    config = configuration

    assert_equal ["server.example.com"], config.all_hosts
    assert_equal 10001, config.ssh.options[:port]
    assert_equal %w[one.example.com two.example.com], config.proxy.hosts
    assert_equal "localhost:10005/casal:test", config.absolute_image
    assert_equal "192.0.2.1:10002:9093", config.accessory("litestream").port
    assert_equal "192.0.2.1:10004:9394", config.accessory("prometheus-exporter").port
  end

  test "no address, port or path of the server is written in the file" do
    assert_empty places(FILE.read)
  end

  test "an address, a port or a path is noticed" do
    {
      "- <%= setting[\"DEPLOY_HOST\"] %>" => ["- 192.0.2.7", "- 2001:db8::7", "- server.example.com"],
      "port: <%= setting[\"DEPLOY_SSH_PORT\"] %>" => ["port: 2222"],
      "localhost:<%= setting[\"REGISTRY_PORT\"] %>\n" => ["localhost:5001\n"],
      "<%= setting[\"METRICS_PORT\"] %>:9394" => ["9500:9394"],
      "<%= setting[\"LITESTREAM_SSH_KEY_HOST_PATH\"] %>" => ["/srv/key", "~/key"]
    }.each do |setting, mistakes|
      mistakes.each do |mistake|
        changed = FILE.read.sub(setting) { mistake }
        assert_not_equal FILE.read, changed
        assert_not_empty places(changed), mistake
      end
    end
  end

  test "an empty or missing value stops the deploy and is named" do
    SETTINGS.each_key do |name|
      ["", nil].each do |value|
        ENV.update SETTINGS.merge(name => value)
        error = assert_raises(RuntimeError) { configuration }
        assert_includes error.message, name
      end
    end
  end

  test "only the container that makes the copies has their key" do
    config = configuration
    with_key = config.accessories.select { |accessory| accessory.volume_args.join.include? "/keys/copies" }

    assert_equal ["litestream"], with_key.map(&:name)
    assert_not_includes config.volume_args.join, "/keys/copies"
  end

  test "every container writes to the journal of the server, which forgets by age" do
    config = configuration
    accessories = config.accessories.map { Kamal::Commands::Accessory.new(config, name: it.name).run.join(" ") }
    commands = [web_command(config), *accessories]

    assert_equal 3, commands.size
    commands.each do |command|
      assert_match(/--log-driver "?journald"?/, command)
      assert_not_includes command, "--log-opt"
    end
  end

  test "the application and its copies use the same volume, also in the first start" do
    config = configuration
    volume = "casal_storage:/rails/storage"

    assert_includes config.volume_args, volume
    assert_includes config.accessory("litestream").volume_args, volume
    assert_equal [volume], Rails.root.join(".github/actions/first_boot/action.yml").read.scan(%r{--volume (\S+:/rails/storage)\b}).flatten.uniq
  end

  test "the web process has a limit of memory, and does not publish a port" do
    config = configuration
    command = web_command(config)

    assert_match(/--memory "?1g"?/, command)
    assert_no_match(/--publish/, command)
    assert_not config.raw_config.proxy.key?("run"), "It would replace how the server's proxy listens, for every application there"
  end

  test "the figures are sent to the container that collects them" do
    config = configuration

    assert_equal config.accessory("prometheus-exporter").service_name, config.raw_config.env["clear"]["PROMETHEUS_EXPORTER_HOST"]
  end

  test "each database that has work or data is copied, to a machine that has to prove which one it is" do
    databases = YAML.load_file(Rails.root.join("config/litestream.yml")).fetch("dbs")

    assert_equal %w[/rails/storage/production.sqlite3 /rails/storage/production_queue.sqlite3], databases.pluck("path")
    databases.flat_map { it["replicas"] }.each { assert_equal "${LITESTREAM_SFTP_HOST_KEY}", it["host-key"] }
    assert_equal Rails.root.join("config/litestream.yml").read.scan(/\$\{(\w+)\}/).flatten.uniq.sort,
      configuration.raw_config.accessories["litestream"]["env"]["clear"].keys.sort
  end

  test "the rehearsal runs the commands that a person is told to restore with" do
    rehearsal, told = %w[.github/workflows/rehearsal.yml docs/first_start.md].map { Rails.root.join(it).read }
    commands = told[/^## 4\..*?(?=^## )/m].scan(/^bin\/kamal .*/)

    assert_equal 4, commands.size
    commands.each { assert_includes rehearsal, it }
  end

  test "the image has the Ruby of the application" do
    assert_includes Rails.root.join("Dockerfile").read, "ARG RUBY_VERSION=#{Rails.root.join(".ruby-version").read.strip.delete_prefix "ruby-"}\n"
  end

  test "what git ignores stays out of the image" do
    ignored, kept_out = %w[.gitignore .dockerignore].map { Rails.root.join(it).readlines(chomp: true).grep_v(/\A(#|!|\z)/) }

    assert_includes ignored, "/import/"
    assert_empty ignored.map { it.start_with?("/") ? it : "**/#{it}" } - kept_out
  end

  test "the first start and every other one ask the same question, with a program the image has" do
    question = "select count(*) from sqlite_schema"

    [".github/actions/first_boot/action.yml", "bin/docker-entrypoint"].each { assert_includes Rails.root.join(it).read, question }
    assert_match(/apt-get install .* sqlite3\b/, Rails.root.join("Dockerfile").read[/ AS base$.*?(?=^FROM)/m])
  end

  test "the proxy in the container keeps no pages, because no purge reaches it" do
    assert_equal 0, configuration.raw_config.env["clear"]["CACHE_SIZE"]
  end

  test "the first start and every other one ask for each value the deploy needs" do
    values = SETTINGS.keys + %w[DEPLOY_HOST_KEY MAIL_ALLOW_LIST RAILS_MASTER_KEY]

    %w[deploy first_boot].each do |name|
      workflow = YAML.load_file(Rails.root.join(".github/workflows/#{name}.yml")).dig("jobs", name)
      assert_equal "production", workflow["environment"]
      assert_equal values.sort, workflow["env"].keys.sort
      assert_equal [*values, "SSH_PRIVATE_KEY"].sort, workflow["steps"].first["run"][/for name in (.*?);/m, 1].tr("\\", " ").split.sort
    end
  end

  test "the server gets every secret, and each one has a source" do
    secrets = configuration.raw_config.env["secret"]
    sources = Rails.root.join(".kamal/secrets").read.scan(/^(\w+)=/).flatten

    assert_equal %w[MAIL_ALLOW_LIST RAILS_MASTER_KEY], secrets.sort
    assert_empty secrets - sources
  end

  private

  def configuration = Kamal::Configuration.create_from(config_file: FILE, version: "test")
  def web_command(config) = Kamal::Commands::App.new(config, role: config.role("web"), host: "server.example.com").run.join(" ")

  # What is left once the values from the environment, the image's digest and what belongs to the
  # inside of a container are taken out.
  def places(content)
    text = content.gsub(/<%.*?%>/m, "SETTING").gsub(/^\s*#.*| # .*/, "").gsub(/@sha256:\h+/, "").gsub("0.0.0.0", "")
    addresses = text.scan(/\b\d+(?:\.\d+){3}\b|\h*:\h*:\h+|\b[\w-]+(?:\.[\w-]+)*\.(?:com|net|org|tokyo|cat|dev|io)\b/)
    ports = text.scan(/(?<=[:\s])\d{2,5}(?=[:\s]|\z)/) - INSIDE_PORTS
    paths = text.scan(%r{(?<=[\s:"])[~/][\w./~-]+}) - INSIDE
    addresses + ports + paths
  end
end
