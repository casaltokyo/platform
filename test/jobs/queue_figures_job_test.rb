require "test_helper"
require "open3"

# In a process of its own, because only production has the tables of the queue.
class QueueFiguresJobTest < ActiveSupport::TestCase
  test "only what is ready is pending, and not what waits for another of its kind" do
    assert_equal({"pending_jobs" => 0, "scheduled_jobs" => 0, "failed_jobs" => 0, "oldest_pending_age_seconds" => 0}, figures(""))

    shown = figures <<~RUBY
      30.times { ProposalJob.perform_later it }
      raise "They do not wait for each other" unless SolidQueue::BlockedExecution.count == 29

      RetentionJob.perform_later
      SolidQueue::ReadyExecution.last.update! created_at: 90.seconds.ago
      RetentionJob.set(wait: 1.hour).perform_later

      RetentionJob.perform_later
      failed = SolidQueue::Job.last
      failed.ready_execution.destroy!
      SolidQueue::FailedExecution.create! job: failed
    RUBY
    assert_in_delta 100, shown.delete("oldest_pending_age_seconds"), 10
    assert_equal({"pending_jobs" => 2, "scheduled_jobs" => 1, "failed_jobs" => 1}, shown)
  end

  private

  # What the exporter shows after the job.
  def figures(prepare)
    Dir.mktmpdir do |folder|
      databases = {"DATABASE_URL" => "main", "CACHE_DATABASE_URL" => "cache", "QUEUE_DATABASE_URL" => "queue"}.transform_values { "sqlite3:#{folder}/#{it}.sqlite3" }
      output, status = Open3.capture2e({**databases, "APP_HOSTS" => "example.com", "RAILS_ENV" => "production", "SECRET_KEY_BASE_DUMMY" => "1"}, "bin/rails", "runner", <<~RUBY, chdir: Rails.root.to_s)
        require "prometheus_exporter/server"
        ActiveRecord::Tasks::DatabaseTasks.prepare_all
        #{prepare}
        collector = PrometheusExporter::Server::Collector.new
        client = PrometheusExporter::Client.new
        client.define_singleton_method(:send) { collector.process it }
        PrometheusExporter::Client.default = client
        QueueFiguresJob.perform_now
        puts collector.prometheus_metrics_text
      RUBY

      assert_predicate status, :success?, output
      output.scan(/^solid_queue_(\w+) (\d+)$/).to_h.transform_values(&:to_i)
    end
  end
end
