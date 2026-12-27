require "prometheus_exporter"
require "prometheus_exporter/client"

# Tells the exporter how the queue is. A job that waits for another of its kind (limits_concurrency) is
# not pending: an album has hundreds of those, and they are not late.
class QueueFiguresJob < ApplicationJob
  def perform
    oldest = SolidQueue::ReadyExecution.minimum(:created_at)

    report "pending_jobs", "Jobs that are ready and that no worker has taken", SolidQueue::ReadyExecution.count
    report "scheduled_jobs", "Jobs for later", SolidQueue::ScheduledExecution.count
    report "failed_jobs", "Jobs that failed without leaving an incident", SolidQueue::FailedExecution.count
    report "oldest_pending_age_seconds", "How long the oldest pending job has been ready", oldest ? (Time.current - oldest).round : 0
  end

  private

  def report(name, help, value)
    PrometheusExporter::Client::RemoteMetric.new(name: "solid_queue_#{name}", help:, type: :gauge, client: PrometheusExporter::Client.default).observe value
  end
end
