require "test_helper"

class AccessCodeTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup { @access_code = AccessCode.ask("anna@example.com") }

  test "the code opens the identity once" do
    assert_match(/\A\d{6}\z/, @access_code.code)
    assert_equal identities(:anna), @access_code.use_with(@access_code.code)
    assert_nil @access_code.use_with(@access_code.code)
  end

  test "the code can be typed with spaces, and in the full width of a Japanese keyboard" do
    assert_equal identities(:anna), @access_code.use_with(" #{@access_code.code.insert(3, " ").tr("0-9", "０-９")} ")
  end

  test "the link opens the identity once, and the code with it" do
    first, second = Array.new(2) { AccessCode.from_link(@access_code.secret) }

    assert_equal identities(:anna), first.use
    assert_nil second.use
    assert_nil AccessCode.from_link(@access_code.secret)
    assert_nil @access_code.use_with(@access_code.code)
  end

  test "a changed link opens nothing" do
    assert_nil AccessCode.from_link(@access_code.secret.sub(/.\z/) { (it == "0") ? "1" : "0" })
    assert_nil AccessCode.from_link(nil)
  end

  test "both fail after 15 minutes" do
    travel 14.minutes
    assert_predicate @access_code, :usable?

    travel 1.minute + 1.second
    assert_nil @access_code.use_with(@access_code.code)
    assert_nil AccessCode.from_link(@access_code.secret)
  end

  test "after 50 wrong tries in a day no code of that person opens, and the link does" do
    guess 9
    assert_equal identities(:anna), AccessCode.ask("anna@example.com").then { it.use_with it.code }

    guess 1
    6.times { assert_nil @access_code.use_with(@access_code.code) }
    assert_equal identities(:anna), AccessCode.from_link(@access_code.secret).use
    assert_equal identities(:carla), AccessCode.ask("carla@example.com").then { it.use_with it.code }

    travel 1.day + 1.second
    assert_equal identities(:anna), AccessCode.ask("anna@example.com").then { it.use_with it.code }
  end

  test "one request uses up only its own tries of the day" do
    51.times { @access_code.use_with wrong_code }

    assert_equal 5, @access_code.wrong_tries
    assert_equal identities(:anna), AccessCode.ask("anna@example.com").then { it.use_with it.code }
  end

  test "four wrong tries leave the right one, and five do not" do
    4.times { assert_nil @access_code.use_with(wrong_code) }
    assert_predicate @access_code, :usable?

    assert_nil @access_code.use_with(wrong_code)
    assert_nil @access_code.use_with(@access_code.code)
    assert_nil AccessCode.from_link(@access_code.secret)
  end

  test "neither the code nor the link is in the database" do
    row = AccessCode.connection.select_one("SELECT * FROM access_codes").values.join(" ")

    assert_includes row, @access_code.id
    assert_not_includes row, @access_code.code
    assert_not_includes row, @access_code.secret
  end

  test "another key of the server gives another code" do
    code = @access_code.code
    before = Rails.application.method(:key_generator)
    Rails.application.define_singleton_method(:key_generator) { ActiveSupport::KeyGenerator.new("another key") }

    assert_not_equal code, @access_code.code
  ensure
    Rails.application.define_singleton_method :key_generator, before
    assert_equal code, @access_code.code
  end

  test "an address is known however it is typed" do
    assert_equal identities(:anna), AccessCode.ask("  Ａnna@Example.com ").identity
  end

  test "an unknown address leaves a row that nothing opens, and no mail" do
    unknown = nil
    perform_enqueued_jobs { unknown = AccessCode.ask("nobody@example.com") }

    assert_nil unknown.use_with(unknown.code)
    assert_nil AccessCode.from_link(unknown.secret)
    assert_empty Fake::PostmarkGateway.sent
    assert_empty Incident.all
  end

  test "an unknown address takes the same work as a known one" do
    known, unknown = %w[anna@example.com nobody@example.com].map { |address| work { AccessCode.ask address } }

    assert_operator known[:queries].size, :>=, 2
    assert_equal ["MailJob"], known[:jobs]
    assert_equal known, unknown
  end

  test "the queued mail does not carry the code" do
    queued = enqueued_jobs.select { it["job_class"] == "MailJob" }.sole.except("enqueued_at", "scheduled_at").to_s

    assert_includes queued, @access_code.id
    assert_not_includes queued, @access_code.code
    assert_not_includes queued, @access_code.secret
  end

  test "a mail that would arrive after its code is over does not leave" do
    clear_enqueued_jobs
    AccessCode.ask "anna@example.com"
    travel 15.minutes + 1.second
    perform_enqueued_jobs
    assert_empty Fake::PostmarkGateway.sent

    AccessCode.ask "anna@example.com"
    perform_enqueued_jobs
    assert_equal 1, Fake::PostmarkGateway.sent.size
  end

  test "old requests are deleted" do
    travel 25.hours
    recent = AccessCode.ask("anna@example.com")
    RetentionJob.perform_now

    assert_equal [recent], AccessCode.all
  end

  private

  def guess(codes)
    codes.times { AccessCode.ask("anna@example.com").then { |code| 5.times { code.use_with "0" } } }
  end

  def wrong_code = format("%06d", (@access_code.code.to_i + 1) % 1_000_000)

  def work(&)
    clear_enqueued_jobs
    queries = capture_sql(&)
    {queries: queries.map { it.gsub(/'[^']*'/, "?") }, jobs: enqueued_jobs.pluck("job_class")}
  end

  def capture_sql
    queries = []
    ActiveSupport::Notifications.subscribed(->(*, payload) { queries << payload[:sql] }, "sql.active_record") { yield }
    queries
  end
end
