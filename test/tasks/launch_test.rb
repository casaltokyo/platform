require "test_helper"
require "rake"
require "support/live_site"

class LaunchTaskTest < ActiveSupport::TestCase
  include LiveSite

  ABOUT = "This is about https://#{HOST}.\n\n"

  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("launch:check")
    @problems, @waiting = [], []
  end

  test "check passes with what waits for a person, and lists it" do
    @waiting = ["The legal text waits."]
    output, = run_task("check")

    assert_match(/^Parts that are on: .*Activitats/, output)
    assert_match(/^Parts that are off: none\.$/, output)
    assert_includes output, "What waits for a person (1):\n- The legal text waits.\n"
    assert_includes output, "What the platform does by itself is ready."
  end

  test "check fails with what is wrong, one line each" do
    @problems = ["One.", "Two."]
    _, errors, status = run_task("check")

    assert_equal ["\nNot ready. What is wrong (2):\n- One.\n- Two.\n", 1], [errors, status]
  end

  test "open fails with what is wrong and with what waits for a person, and passes without either" do
    @waiting = ["The legal text waits."]
    assert_equal [ABOUT, "The site cannot open yet (1):\n- The legal text waits.\n", 1], run_task("open")

    @problems, @waiting = ["One."], []
    assert_equal [ABOUT, "The site cannot open yet (1):\n- One.\n", 1], run_task("open")

    @problems = []
    assert_equal ["#{ABOUT}The site can open. Nothing is wrong and nothing waits for a person.\n", "", 0], run_task("open")
  end

  test "both look at the first address of the site, or at the one that is asked for" do
    run_task "check"
    run_task "open", "www.example.com"

    assert_equal [HOST, "www.example.com"], @hosts
  end

  test "of several addresses it says which one it looked at, and what is left for later" do
    @addresses = [HOST, "www.example.com"]
    output, = run_task("open")

    assert_equal [HOST], @hosts
    assert_includes output, "This is about https://#{HOST}.\nOnce the domain has moved, look at the other addresses too: bin/rails \"launch:check[www.example.com]\"."
  end

  test "without an address there is nothing to look at" do
    @addresses = []
    assert_equal ["No address to look at: APP_HOSTS is empty.\n", 1], run_task("open").last(2)
  end

  test "the addresses of a file are looked at too" do
    Tempfile.create do |file|
      file.write "/one\n/two\n"
      file.close
      ENV["LIST"] = file.path
      run_task "check"
    end
    assert_equal %w[/one /two], @lists.sole
  ensure
    ENV.delete "LIST"
  end

  test "a site that does not answer is said plainly" do
    @problems = -> { raise Launch::Unreachable, "https://#{HOST} does not answer (SocketError)" }

    %w[check open].each { assert_equal ["Not checked. https://#{HOST} does not answer (SocketError). Run this again in some minutes. If it says the same, tell whoever maintains the platform.\n", 1], run_task(it).last(2) }
  end

  test "what somebody confirms is kept, shown in the list and can be taken back" do
    2.times { assert_match(/\AConfirmed: On a real iPhone/, run_task("confirm", "phones").first) }
    assert LaunchStep.done?("phones")
    assert_match(/^\[x\] phones: .*\n\[ \] postmark_domain: /, run_task("confirm").first)

    assert_match(/\ANot confirmed any more/, run_task("take_back", "phones").first)
    assert_not LaunchStep.done?("phones")
  end

  test "a name that is none is refused with those that there are" do
    _, errors, status = run_task("confirm", "telephones")

    assert_match(/\AThere is no "telephones"\. There are: alerts, /, errors)
    assert_equal [1, 0], [status, LaunchStep.count]
  end

  private

  # What it printed, what it complained about, and how it ended.
  def run_task(name, *arguments)
    before, Rails.configuration.x.site_hosts = Rails.configuration.x.site_hosts, @addresses || [HOST]
    problems, waiting, hosts, lists = @problems, @waiting, @hosts ||= [], @lists ||= []
    status = 0
    real = Launch::Check.method(:new)
    check = real.call(HOST)
    check.define_singleton_method(:problems) { problems.respond_to?(:call) ? problems.call : problems }
    Launch::Check.define_singleton_method(:new) { |host, other_addresses:| hosts.push(host) && lists.push(other_addresses) && check }
    Launch::Waiting.define_singleton_method(:new) { Struct.new(:list).new(waiting) }
    output = capture_io do
      Rake::Task["launch:#{name}"].execute Rake::TaskArguments.new([(name.in?(%w[check open]) ? :host : :name)], arguments)
    rescue SystemExit => exit
      status = exit.status
    end
    [*output, status]
  ensure
    Rails.configuration.x.site_hosts = before
    [Launch::Check, Launch::Waiting].each { |stub| stub.singleton_class.remove_method :new if stub.singleton_methods(false).include? :new }
  end
end
