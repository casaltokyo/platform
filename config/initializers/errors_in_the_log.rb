# The log names an error as an incident does: without the message of an unexpected one, which can
# quote somebody's data.

# An error that the code handles and goes on from would otherwise be told to nobody.
class HandledErrorLog
  def report(error, handled:, **)
    Rails.logger.error "Handled: #{Incident.describe error}" if handled
  end
end

Rails.error.subscribe HandledErrorLog.new

# In place of three lines of Active Job that write the message.
module JobErrorLog
  def enqueue_retry(event) = info { "Retrying #{failure_in event}" }
  def retry_stopped(event) = error { "Stopped retrying #{failure_in event}" }
  def discard(event) = error { "Discarded #{failure_in event}" }

  private

  def failure_in(event)
    job, error = event.payload.values_at(:job, :error)
    "#{job.class} (Job ID: #{job.job_id}) after #{job.executions} attempts: #{Incident.describe error}"
  end
end

ActiveSupport.on_load(:active_job) { ActiveJob::LogSubscriber.prepend JobErrorLog }
