# Tries a failed job four more times in about six minutes, and then leaves an incident from which the
# board can start it again.
module LeavesIncident
  extend ActiveSupport::Concern

  included do
    # They can hold an address or the code for signing in.
    self.log_arguments = false

    retry_on(StandardError, attempts: 5, wait: :polynomially_longer) { |job, error| job.leave_incident error }
    discard_on(ApplicationGateway::Refused) { |job, error| job.leave_incident error }
    # Nothing is left to do for a record that was deleted.
    discard_on(ActiveJob::DeserializationError) { |job, error| error.cause.is_a?(ActiveRecord::RecordNotFound) ? job.solve_incident : job.leave_incident(error) }

    # An error here must not repeat work that is done.
    after_perform { Rails.error.handle { solve_incident } }
  end

  def leave_incident(error)
    Incident.leave error, key: incident_key, kind: self.class.name.underscore, job: serialize
  end

  def solve_incident = Incident.solve(key: incident_key)

  private

  # The same job with the same arguments is the same failure.
  def incident_key = "#{self.class.name}/#{Digest::SHA256.hexdigest serialize["arguments"].to_json}"
end
