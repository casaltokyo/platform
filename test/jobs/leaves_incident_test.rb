require "test_helper"

class LeavesIncidentTest < ActiveJob::TestCase
  # Stands for a write to a calendar.
  class CalendarJob < ApplicationJob
    cattr_accessor :failure, :written

    def perform(date)
      raise failure if failure
      self.written = date
    end
  end

  setup do
    CalendarJob.failure = ApplicationGateway::Unavailable.new("calendar.example.com: 503")
    CalendarJob.written = nil
  end

  test "a write that fails five times leaves one incident with the reason, and a retry that works closes it" do
    perform_enqueued_jobs { CalendarJob.perform_later "2027-03-14" }

    assert_performed_jobs 5
    incident = Incident.sole
    assert_equal "calendar.example.com: 503", incident.reason
    assert_equal ["incident", incident], BoardNotice.sole.then { [it.kind, it.subject] }

    CalendarJob.failure = nil
    perform_enqueued_jobs { incident.try_again }

    assert_equal "2027-03-14", CalendarJob.written
    assert_predicate incident.reload.closed_at, :present?
    assert_nil incident.job
  end

  test "a retry that fails has five tries again and stays one incident" do
    2.times { perform_enqueued_jobs { Incident.any? ? Incident.sole.try_again : CalendarJob.perform_later("2027-03-14") } }

    assert_performed_jobs 10
    assert_equal [2, nil], Incident.sole.then { [it.times, it.retried_at] }
    assert_equal 1, BoardNotice.count
  end

  test "another day that fails is another incident" do
    perform_enqueued_jobs { %w[2027-03-14 2027-03-15].each { CalendarJob.perform_later it } }

    assert_equal 2, Incident.unsolved.count
  end

  test "a failure that another try cannot fix is not tried again" do
    CalendarJob.failure = ApplicationGateway::Refused.new("no")
    perform_enqueued_jobs { CalendarJob.perform_later "2027-03-14" }

    assert_performed_jobs 1
    assert_equal 1, Incident.unsolved.count
  end

  test "two clicks start one retry, and a retry that was lost can be started again" do
    perform_enqueued_jobs { CalendarJob.perform_later "2027-03-14" }
    first, second = Array.new(2) { Incident.sole }

    assert_enqueued_jobs(1) { [first, second].each(&:try_again) }
    assert_not_predicate first, :retryable?

    travel 61.minutes
    assert_predicate first, :retryable?
    assert_enqueued_jobs(1) { first.try_again }
  end

  test "work that is done is not repeated when its incident cannot be closed" do
    CalendarJob.failure = nil
    solve = Incident.method(:solve)
    Incident.define_singleton_method(:solve) { |**| raise ActiveRecord::StatementTimeout }
    perform_enqueued_jobs { CalendarJob.perform_later "2027-03-14" }

    assert_equal "2027-03-14", CalendarJob.written
    assert_performed_jobs 1
  ensure
    Incident.define_singleton_method :solve, solve
  end

  test "an error of our own names its class and place, and not its message, which can quote somebody's data" do
    CalendarJob.failure = ArgumentError.new("anna@example.com")
    perform_enqueued_jobs { CalendarJob.perform_later "2027-03-14" }

    assert_match(/\AArgumentError, test\/jobs\/leaves_incident_test.rb:\d+/, Incident.sole.reason)
    assert_not_includes Incident.sole.reason, "anna"
  end

  test "a job whose record was deleted leaves nothing" do
    part = Part[:newsletter]
    CalendarJob.perform_later part
    part.destroy!
    perform_enqueued_jobs only: CalendarJob

    assert_performed_jobs 1
    assert_empty Incident.all
  end

  test "a job whose record cannot be read for another reason leaves an incident" do
    CalendarJob.failure = nil
    CalendarJob.perform_later Part[:newsletter]
    find = Part.method(:find)
    Part.define_singleton_method(:find) { |*| raise ActiveRecord::StatementTimeout }
    perform_enqueued_jobs
    Part.define_singleton_method :find, find

    assert_predicate Incident.sole, :retryable?
    perform_enqueued_jobs { Incident.sole.try_again }
    assert_equal Part[:newsletter], CalendarJob.written
    assert_predicate Incident.sole.closed_at, :present?
  ensure
    Part.define_singleton_method :find, find
  end

  test "a retry of a job whose limit depends on its record can be put in the queue" do
    file = StoredFile.look_at("a", store: "test").then { StoredFile.sole }
    StoredFileJob.new(file).leave_incident ActiveRecord::StatementTimeout.new
    keys = []
    enqueue = StoredFileJob.queue_adapter.method(:enqueue)
    # Solid Queue asks for the key here.
    StoredFileJob.queue_adapter.define_singleton_method(:enqueue) { |job| keys << job.concurrency_key && enqueue.call(job) }

    assert_enqueued_with(job: StoredFileJob, args: [file]) { assert Incident.sole.try_again }
    assert_equal ["StoredFileJob/removal"], keys
  end

  test "a retry of a job whose record was deleted closes the incident" do
    part = Part[:newsletter]
    CalendarJob.new(part).leave_incident ActiveRecord::StatementTimeout.new
    part.destroy!

    assert_no_enqueued_jobs(only: CalendarJob) { assert Incident.sole.try_again }
    assert_predicate Incident.sole.closed_at, :present?
  end

  test "a retry whose record cannot be read for another reason can be asked for again" do
    CalendarJob.new(Part[:newsletter]).leave_incident ActiveRecord::StatementTimeout.new
    find = Part.method(:find)
    Part.define_singleton_method(:find) { |*| raise ActiveRecord::StatementTimeout }

    assert_raises(ActiveJob::DeserializationError) { Incident.sole.try_again }
    assert_predicate Incident.sole, :retryable?
  ensure
    Part.define_singleton_method :find, find
  end

  test "an error that the code goes on from is in the log, without its message" do
    log = StringIO.new
    before, Rails.logger = Rails.logger, ActiveSupport::Logger.new(log)
    Rails.error.handle { raise ArgumentError, "anna@example.com" }
    Rails.error.report ArgumentError.new("anna@example.com"), handled: false

    assert_match(/^Handled: ArgumentError, test.*^Unhandled: ArgumentError, test/m, log.string)
    assert_not_includes log.string, "anna"
  ensure
    Rails.logger = before
  end

  test "a retry that could not be put in the queue can be asked for again" do
    CalendarJob.failure = ApplicationGateway::Refused.new("no")
    perform_enqueued_jobs { CalendarJob.perform_later "2027-03-14" }
    incident = Incident.sole
    incident.define_singleton_method(:retried_job) { raise ActiveRecord::StatementTimeout }

    assert_raises(ActiveRecord::StatementTimeout) { incident.try_again }
    assert_predicate Incident.sole, :retryable?
  end

  test "the log of a job that fails names the error without its message" do
    CalendarJob.failure = ArgumentError.new("anna@example.com")
    log = StringIO.new
    before, ActiveJob::Base.logger = ActiveJob::Base.logger, ActiveSupport::Logger.new(log)
    perform_enqueued_jobs { CalendarJob.perform_later "2027-03-14" }
    CalendarJob.failure = ApplicationGateway::Refused.new("no")
    perform_enqueued_jobs { CalendarJob.perform_later "2027-03-14" }

    assert_equal 4, log.string.scan(/^.*Retrying .*ArgumentError, test/).size
    assert_match(/Stopped retrying .*ArgumentError, test/, log.string)
    assert_match(/Discarded .*: no$/, log.string)
    assert_not_includes log.string, "anna"
  ensure
    ActiveJob::Base.logger = before
  end

  test "a retry whose record was deleted meanwhile closes the incident" do
    part = Part[:newsletter]
    perform_enqueued_jobs { CalendarJob.perform_later part }
    assert Incident.sole.try_again
    part.destroy!
    perform_enqueued_jobs

    assert_predicate Incident.sole.closed_at, :present?
  end

  test "what each job and each kind of row does has a name for the board" do
    Rails.autoloaders.main.eager_load
    kinds = [*ApplicationJob.descendants, MailJob].map(&:name).grep_v(/Test::/).map(&:underscore)
    kinds += ApplicationRecord.descendants.select { it.include?(Claimable) && !it.name.include?("Test::") }.map { it.model_name.singular }

    assert_includes kinds, "carry_out_job"
    assert_includes kinds, "webhook_event"
    kinds.each { assert I18n.exists?("gestio.incidents.what.#{it}", :ca), "gestio.incidents.what.#{it} is missing" }
  end
end
