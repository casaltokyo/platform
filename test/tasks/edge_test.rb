require "test_helper"
require "rake"

class EdgeTaskTest < ActiveSupport::TestCase
  ZONE = "https://api.cloudflare.com/client/v4/zones/zone"
  HOST = "casal.example.com"

  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("edge:apply")
    Rails.configuration.x.site_hosts = [HOST]
  end

  teardown { Rails.configuration.x.site_hosts = [] }

  test "apply sends every setting, and the rules name the site's hosts" do
    stub_request(:any, /#{Regexp.escape ZONE}/o).to_return body: "{}"
    output = apply

    assert_equal "Sent 10 settings to Cloudflare.\n", output
    assert_requested :patch, "#{ZONE}/settings/browser_cache_ttl", body: {value: 0}
    assert_requested :put, "#{ZONE}/bot_management", body: {fight_mode: false}
    assert_requested(:put, "#{ZONE}/rulesets/phases/http_request_cache_settings/entrypoint") do |request|
      store, *never = JSON.parse(request.body).fetch("rules")
      assert_equal "(http.host in {\"#{HOST}\"})", store["expression"]
      assert_equal "bypass_by_default", store.dig("action_parameters", "edge_ttl", "mode")
      assert_equal({"cache_deception_armor" => true}, store.dig("action_parameters", "cache_key"))
      assert_equal [false, false], never.map { it.dig("action_parameters", "cache") }
      assert_equal "(http.host in {\"#{HOST}\"} and any(http.request.headers[\"turbo-frame\"][*] ne \"\"))", never.first["expression"]
      assert_includes never.last["expression"], "/gestio"
    end
  end

  test "apply without keys sends nothing and names them" do
    output = on_the_server { run_task "edge:apply" }

    assert_equal "Nothing sent to Cloudflare. Missing keys: cloudflare_api_token, cloudflare_zone_id, CLOUDFLARE_DEPLOY_TOKEN\n", output
  end

  test "apply uses the key of the deploy, and never the one that the application purges with" do
    stub_request(:any, /#{Regexp.escape ZONE}/o).to_return body: "{}"
    apply

    assert_requested :any, /#{Regexp.escape ZONE}/o, headers: {"Authorization" => "Bearer deploy"}, times: 10
    assert_not_requested :any, /#{Regexp.escape ZONE}/o, headers: {"Authorization" => "Bearer purge"}
    assert_equal "Nothing sent to Cloudflare. Missing keys: CLOUDFLARE_DEPLOY_TOKEN\n", apply(token: "")
  end

  test "apply sends the rest when Cloudflare refuses a setting, and fails with the name of each refused one" do
    stub_request(:any, /#{Regexp.escape ZONE}/o).to_return body: "{}"
    %w[settings/always_online bot_management].each do |path|
      stub_request(:any, "#{ZONE}/#{path}").to_return status: 403, body: {errors: [{code: 10000, message: "Authentication error"}]}.to_json
    end
    failure = assert_raises(SystemExit) { apply }

    assert_equal <<~TEXT.chomp, failure.message
      Cloudflare refused 2 of 10 settings.
      settings/always_online: api.cloudflare.com: 403 10000 Authentication error
      bot_management: api.cloudflare.com: 403 10000 Authentication error
    TEXT
    assert_requested :put, "#{ZONE}/rulesets/phases/http_request_cache_settings/entrypoint"
    assert_requested :patch, "#{ZONE}/settings/rum"
  end

  test "apply fails when Cloudflare does not answer" do
    stub_request(:any, /#{Regexp.escape ZONE}/o).to_return status: 503, body: "{}"

    assert_raises(ApplicationGateway::Unavailable) { apply }
  end

  test "purge asks for the whole site" do
    run_task "edge:purge"

    assert_equal ["site"], EdgePurge.pluck(:tag)
  end

  test "every deploy purges the site, and gives the server no key that can change the zone" do
    commands = Rails.root.join(".kamal/hooks/post-deploy").readlines(chomp: true).grep(/^kamal/)

    assert_match(/app exec .*edge:purge"$/, commands.first)
    assert_empty commands.grep(/edge:apply/)
    assert_not_includes Rails.root.join("config/deploy.yml").read + Rails.root.join(".kamal/secrets").read, "CLOUDFLARE"
  end

  test "verify is content when public pages are stored and the others are not" do
    answer "/", hit
    answer "/gestio", private_page

    assert_empty problems
  end

  test "verify gives a page that was just purged another chance" do
    stub_request(:get, "https://#{HOST}/").to_return({headers: hit.merge("CF-Cache-Status" => "MISS")}, {headers: hit})
    answer_frame "/", private_page
    answer "/gestio", private_page

    assert_empty problems
  end

  test "verify names each address that is wrong, and why" do
    {
      ["/", hit.merge("CF-Cache-Status" => "BYPASS")] => "is not stored",
      ["/", hit.merge("Set-Cookie" => "a=1")] => "sets a cookie",
      ["/", hit.merge("Cache-Control" => "public, max-age=14400")] => "browsers may keep it",
      ["/gestio", private_page.merge("CF-Cache-Status" => "HIT")] => "is stored",
      ["/gestio", private_page.merge("CF-Cache-Status" => "REVALIDATED")] => "is stored",
      ["/gestio", {}] => "does not forbid storing it"
    }.each do |(path, headers), problem|
      answer "/", hit
      answer "/gestio", private_page
      answer path, headers

      assert_match(/\A#{HOST}#{path}: #{problem}/, problems.sole)
    end
  end

  test "verify asks twice for a page that must not be stored, because the first answer can come before it is stored" do
    answer "/", hit
    stub_request(:get, "https://#{HOST}/gestio").to_return({headers: private_page.merge("CF-Cache-Status" => "MISS")}, {headers: private_page.merge("CF-Cache-Status" => "HIT")})

    assert_equal ["#{HOST}/gestio: is stored"], problems
  end

  test "verify notices a stored page that a Turbo Frame gets" do
    answer "/gestio", private_page

    {hit => "is stored", hit.merge("CF-Cache-Status" => "BYPASS") => "does not forbid storing it"}.each do |frame, problem|
      answer "/", hit, frame: frame
      assert_equal ["#{HOST}/: in a Turbo Frame, #{problem}"], problems
    end
  end

  test "verify notices a stored error in the place of a page" do
    answer "/", hit
    answer "/gestio", private_page
    stub_request(:get, "https://#{HOST}/").to_return(status: 404, headers: hit)

    assert_equal ["#{HOST}/: answers 404"], problems
  end

  test "verify does not take a list without public pages for a success" do
    assert_raises(RuntimeError) { EdgeCheck.new(HOST, pause: 0).problems [] }
  end

  test "verify fails with what it found, and says so when all is well" do
    SiteAddresses.list.each { |address| answer address.path, address.public? ? hit : private_page }
    answer_for_files
    assert_equal "Cloudflare stores the public pages and files, and a deleted file is gone. Private files were not looked at: this check has no session.\n", run_task("edge:verify")
    assert_requested :get, %r{\Ahttps://#{HOST}/fitxers-publics/}o, at_least_times: 1

    answer "/gestio", hit
    output = capture_io { assert_raises(SystemExit) { Rake::Task["edge:verify"].execute } }
    assert_equal ["", "#{HOST}/gestio: is stored\n"], output
  end

  test "verify looks at a file of its own on every host, and leaves nothing behind" do
    hosts = [HOST, "www.example.com"]
    answer_for_files
    assert_empty EdgeCheck.problems_with_files(hosts, pause: 0)

    hosts.each { assert_requested :get, %r{\Ahttps://#{it}/fitxers-publics/\w+\.bin\z}, at_least_times: 3 }
    assert_not ActiveStorage::Blob.exists?(service_name: StoredFile::PUBLIC)
  end

  test "verify names what is wrong with a stored file, and says that the deletion was not checked" do
    {
      {"CF-Cache-Status" => "MISS"} => "is not stored",
      {"Cache-Control" => "public, max-age=2592000"} => "browsers may keep it for another time",
      {"Set-Cookie" => "a=1"} => "sets a cookie"
    }.each do |headers, problem|
      answer_for_files(headers:)
      wrong, unchecked = EdgeCheck.problems_with_files([HOST], pause: 0)

      assert_match(/\A#{HOST}\/.*: #{problem}/, wrong)
      assert_match(/\ANot checked: whether a deleted file/, unchecked)
    end

    answer_for_files(body: "another")
    assert_match(/: is another file\z/, EdgeCheck.problems_with_files([HOST], pause: 0).first)

    answer_for_files(parts: false)
    assert_match(/a part of it answers 200/, EdgeCheck.problems_with_files([HOST], pause: 0).first)
    assert_not ActiveStorage::Blob.exists?(service_name: StoredFile::PUBLIC)
  end

  test "verify notices a deleted file that Cloudflare still has" do
    answer_for_files(forgets: false)

    stub_const EdgeCheck, :DELETED_WITHIN, 0.seconds do
      assert_match(/was deleted and still answers 200\z/, EdgeCheck.problems_with_files([HOST], pause: 0).sole)
    end
  end

  test "verify says plainly that a host does not answer" do
    stub_request(:get, /#{HOST}/o).to_timeout
    output = capture_io { assert_raises(SystemExit) { Rake::Task["edge:verify"].execute } }

    assert_match(/\ANot checked, because a host does not answer. #{HOST}: /o, output.last)
  end

  test "verify without a host is not a success" do
    Rails.configuration.x.site_hosts = []

    capture_io { assert_raises(SystemExit) { Rake::Task["edge:verify"].execute } }
  end

  test "verify does not ask for the pages of a part that is off" do
    assert_includes SiteAddresses.list.map(&:path), "/"
    Part[:public_site].switch_off

    assert_not_includes SiteAddresses.list.map(&:path), "/"
    assert_includes SiteAddresses.list.map(&:path), "/gestio"
  end

  test "verify has nothing to look at while the public site is off" do
    Part[:public_site].switch_off

    assert_equal "Nothing was checked: the public site is off.\n", run_task("edge:verify")
  end

  private

  def run_task(name)
    capture_io { Rake::Task[name].execute }.first
  end

  def apply(token: "deploy")
    before = ENV["CLOUDFLARE_DEPLOY_TOKEN"]
    ENV["CLOUDFLARE_DEPLOY_TOKEN"] = token
    on_the_server(cloudflare_api_token: "purge", cloudflare_zone_id: "zone") { run_task "edge:apply" }
  ensure
    ENV["CLOUDFLARE_DEPLOY_TOKEN"] = before
  end

  def problems
    addresses = [["/", "public/home"], ["/gestio", "gestio/parts"]].map { |path, controller| SiteAddresses::Address.new(path:, controller:) }
    EdgeCheck.new(HOST, pause: 0).problems addresses
  end

  def answer(path, headers, frame: private_page)
    stub_request(:get, "https://#{HOST}#{path}").to_return(headers:)
    answer_frame path, frame
  end

  def answer_frame(path, headers)
    stub_request(:get, "https://#{HOST}#{path}").with(headers: {"Turbo-Frame" => "check"}).to_return(headers:)
  end

  def answer_for_files(headers: {}, parts: true, forgets: true, body: nil)
    stored = {}
    stub_request(:get, %r{/fitxers-publics/}).to_return do |request|
      key = File.basename(request.uri.path)
      blob = ActiveStorage::Blob.find_by(key:)
      stored[key] = blob.download if blob
      next {status: 404} unless blob || !forgets

      part = parts && request.headers["Range"]
      {status: part ? 206 : 200, body: body || (part ? stored[key][1..3] : stored[key]), headers: {"Cache-Control" => "max-age=86400, public, s-maxage=2592000", "CF-Cache-Status" => "HIT", **headers}}
    end
  end

  def hit = {"Cache-Control" => "max-age=0, public, s-maxage=86400", "CF-Cache-Status" => "HIT"}
  def private_page = {"Cache-Control" => "no-store", "CF-Cache-Status" => "BYPASS"}
end
