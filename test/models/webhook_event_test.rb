require "test_helper"
require "support/sample_webhook"

# Also the tests of Claimable, on the first model that has it.
class WebhookEventTest < ActiveJob::TestCase
  # Stands for a newsletter, which sends many rows in one request.
  class Batch < ApplicationRecord
    self.table_name = "webhook_events"
    include Claimable

    default_scope { where source: "batch" }

    cattr_accessor :requests, default: []

    def self.carry_out_unfinished
      rows = claim(limit: 100)
      requests << rows.map(&:outside_id)
      rows.each(&:finish)
    end

    def carry_out_later = nil
  end

  setup { SampleWebhook.failure = nil }

  test "the same message delivered twice runs once" do
    perform_enqueued_jobs { 2.times { receive } }

    assert_equal 1, WebhookEvent.count
    assert_equal 1, results
  end

  test "once worked on, the text is in its place and no longer in the stored message" do
    event = receive
    perform_enqueued_jobs

    assert_equal "bon dia", SampleWebhook::Result.sole.content
    assert_nil event.reload.payload
    assert_equal ["done", "message-1"], [event.state, event.outside_id]
  end

  test "a message stored just before the process died is finished by the job of every minute" do
    event = receive
    clear_enqueued_jobs
    perform_enqueued_jobs { UnfinishedWorkJob.perform_later }

    assert_predicate event.reload, :done?
    assert_equal 1, results
  end

  test "a message claimed by a worker that died is taken again after 10 minutes" do
    event = receive
    event.claim

    travel 9.minutes
    perform_enqueued_jobs { UnfinishedWorkJob.perform_later }
    assert_predicate event.reload, :in_progress?

    travel 1.minute + 1.second
    perform_enqueued_jobs { UnfinishedWorkJob.perform_later }
    assert_predicate event.reload, :done?
    assert_equal 1, results
  end

  test "two workers that look at the same moment do not take the same row" do
    event = receive
    first, second = Array.new(2) { WebhookEvent.find event.id }

    assert first.claim
    assert_not second.claim
    assert_equal 1, event.reload.attempts
  end

  test "several rows are claimed at once, up to a limit and the oldest first" do
    events = Array.new(3) { |index| receive("message-#{index}").tap { travel 1.second } }

    assert_equal events.first(2), WebhookEvent.claim(limit: 2)
    assert_equal events.last(1), WebhookEvent.claim(limit: 2)
  end

  test "a row deleted while others are claimed does not hold them back" do
    first, second = receive("message-1"), receive("message-2")
    second.class.where(id: second.id).delete_all

    assert_equal [true, false], [first, second].map(&:claim)
  end

  test "a model whose rows cannot be read does not stop the others, and every error is told" do
    sending = Batch.method(:carry_out_unfinished)
    event = receive
    clear_enqueued_jobs
    Batch.define_singleton_method(:carry_out_unfinished) { raise ArgumentError }
    Batch.define_singleton_method(:give_up_abandoned) { raise ActiveRecord::StatementTimeout }

    [Batch, WebhookEvent].permutation.each do |models|
      job = UnfinishedWorkJob.new
      job.define_singleton_method(:models) { models }
      assert_enqueued_with(job: CarryOutJob, args: [event]) do
        assert_error_reported(ArgumentError) { assert_raises(ActiveRecord::StatementTimeout) { job.perform } }
      end
    end
  ensure
    Batch.singleton_class.remove_method :give_up_abandoned
    Batch.define_singleton_method :carry_out_unfinished, sending
  end

  test "a row of a batch that another worker took does not stop the end of the others" do
    rows = %w[1 2].map { Batch.create! outside_id: it }.each(&:claim)
    Batch.where(id: rows.first.id).update_all claimed_at: 1.minute.from_now
    rows.each(&:finish)

    assert_equal %w[in_progress done], rows.map { it.reload.state }
  end

  test "work that is done stays done when its incident cannot be closed" do
    event = receive
    solve = Incident.method(:solve)
    Incident.define_singleton_method(:solve) { |**| raise ActiveRecord::StatementTimeout }
    assert_error_reported(ActiveRecord::StatementTimeout) { event.carry_out }

    assert_predicate event.reload, :done?
  ensure
    Incident.define_singleton_method :solve, solve
  end

  test "a model that sends its rows together does not send them one by one" do
    Batch.requests = []
    assert_no_enqueued_jobs { %w[1 2].each { Batch.create! outside_id: it } }

    Batch.carry_out_unfinished
    assert_equal [%w[1 2]], Batch.requests
    assert_equal 2, Batch.done.count
  end

  test "a row claimed with others that stops the process each time ends as an incident too" do
    receive
    5.times { WebhookEvent.claim(limit: 1).then { travel 11.minutes } }

    assert_empty WebhookEvent.claim(limit: 1)
    assert_predicate WebhookEvent.sole, :failed?
    assert_equal 1, Incident.unsolved.count
  end

  test "a worker that was so slow that another took its row changes nothing" do
    slow = receive
    slow.claim
    travel 11.minutes
    WebhookEvent.find(slow.id).claim

    assert_raises(Claimable::ClaimLost) { slow.finish! }
    slow.give_back ApplicationGateway::Refused.new("no")
    assert_predicate slow.reload, :in_progress?
    assert_empty Incident.all
  end

  test "a row that is due later waits" do
    event = WebhookEvent.new(source: "sample", outside_id: "later", payload: {text: "bon dia"}.to_json, due_at: 5.minutes.from_now)
    assert_no_enqueued_jobs { event.save! }
    perform_enqueued_jobs { UnfinishedWorkJob.perform_later }
    assert_predicate event.reload, :pending?

    travel 6.minutes
    perform_enqueued_jobs { UnfinishedWorkJob.perform_later }
    assert_predicate event.reload, :done?
  end

  test "work that fails leaves nothing half done and is tried again later" do
    SampleWebhook.failure = ArgumentError.new("wrong")
    event = receive
    perform_enqueued_jobs

    assert_equal 0, results
    assert_equal ["pending", 1], [event.reload.state, event.attempts]
    assert_operator event.due_at, :>, Time.current
    assert_empty Incident.all
  end

  test "work that fails five times leaves one incident, and a retry that works closes it" do
    event = fail_for_good
    incident = Incident.sole
    assert_equal event, incident.record
    assert_match(/\AArgumentError, test/, incident.reason)
    assert_equal 5, event.attempts

    SampleWebhook.failure = nil
    perform_enqueued_jobs { incident.try_again }

    assert_predicate event.reload, :done?
    assert_predicate incident.reload.closed_at, :present?
  end

  test "the tries are 1, 4, 9 and 16 minutes apart" do
    freeze_time
    event = receive
    waits = Array.new(4) do
      event.claim
      event.give_back ApplicationGateway::Unavailable.new("503")
      (event.due_at - Time.current).tap { travel it }
    end

    assert_equal [1, 4, 9, 16].map { it.minutes.to_f }, waits
  end

  test "work that must not be repeated ends as an incident after a crash, and waits for the board" do
    Batch.repeatable = false
    row = Batch.create! outside_id: "1"
    row.claim
    travel 11.minutes
    assert_empty Batch.claim(limit: 1)
    UnfinishedWorkJob.perform_now

    assert_equal ["failed", 1], row.reload.then { [it.state, it.attempts] }
    assert_equal row, Incident.sole.record
  ensure
    Batch.repeatable = true
  end

  test "work that must not be repeated is not tried again when its end cannot be written" do
    Batch.repeatable = false
    row = Batch.create! outside_id: "1"
    row.define_singleton_method(:work) {}
    row.define_singleton_method(:finish!) { raise ActiveRecord::StatementTimeout }
    row.carry_out

    assert_predicate row.reload, :failed?
    assert_equal row, Incident.sole.record
  ensure
    Batch.repeatable = true
  end

  test "a retry that arrives when the content has just gone starts nothing" do
    event = fail_for_good
    WebhookEvent.update_all payload: nil

    assert_not Incident.sole.try_again
    assert_nil Incident.sole.retried_at
    assert_predicate event.reload, :failed?
  end

  test "a refusal is an incident at once" do
    SampleWebhook.failure = ApplicationGateway::Refused.new("no")
    event = receive
    perform_enqueued_jobs

    assert_predicate event.reload, :failed?
    assert_equal "no", Incident.sole.reason
  end

  test "work that stops the process each time ends as an incident" do
    event = receive
    clear_enqueued_jobs
    5.times { event.claim.then { travel 11.minutes } }
    perform_enqueued_jobs { UnfinishedWorkJob.perform_later }

    assert_predicate event.reload, :failed?
    assert_equal 0, results
    assert_equal 1, Incident.unsolved.count
  end

  test "the content of a message that failed goes after 30 days, and with it the retry" do
    event = fail_for_good
    waiting = WebhookEvent.create!(source: "sample", outside_id: "waiting", payload: "{}", due_at: 1.year.from_now)

    travel 29.days
    RetentionJob.perform_now
    assert_predicate event.reload.payload, :present?
    assert_predicate Incident.sole, :retryable?

    travel 1.day + 1.minute
    RetentionJob.perform_now
    assert_nil event.reload.payload
    assert_equal "{}", waiting.reload.payload
    assert_equal "message-1", event.outside_id
    assert_not_predicate Incident.sole, :retryable?
  end

  private

  def receive(outside_id = "message-1") = WebhookEvent.receive(source: "sample", outside_id:, payload: {text: "bon dia"}.to_json)

  def results = SampleWebhook::Result.where(content: "bon dia").count

  def fail_for_good
    SampleWebhook.failure = ArgumentError.new("wrong")
    event = receive
    5.times do
      perform_enqueued_jobs { UnfinishedWorkJob.perform_later }
      travel 20.minutes
    end
    event.reload
  end
end
