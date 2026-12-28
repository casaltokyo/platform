# Something that failed for good and waits for the board. The same failure again adds to the
# incident that is still open.
class Incident < ApplicationRecord
  # Longer than five tries take. After it, the job of the retry was lost.
  RETRY_LOST_AFTER = 1.hour

  belongs_to :record, polymorphic: true, optional: true
  has_many :board_notices, as: :subject, dependent: :delete_all

  scope :unsolved, -> { where(closed_at: nil) }

  scope :not_being_retried, -> { where(retried_at: nil).or(where(retried_at: ..RETRY_LOST_AFTER.ago)) }

  # That Discord fails cannot be told there.
  after_create -> { board_notices.create! kind: "incident" }, unless: -> { kind == BoardNotice.model_name.singular }

  # Either record or job says what to try again.
  def self.leave(error, key:, kind:, record: nil, job: nil)
    Rails.error.report error, handled: true

    transaction do
      incident = unsolved.find_or_initialize_by(key:)
      incident.update! kind:, record:, job:, reason: describe(error), retried_at: nil, times: incident.times + 1
    end
  end

  # The message of any other error can quote the data it failed on, and an incident outlives that data.
  def self.describe(error)
    case error
    when ApplicationGateway::Failure then error.message.truncate(500)
    else [error.class, *Rails.backtrace_cleaner.clean(error.backtrace.to_a).first].join(", ")
    end
  end

  def self.solve(key:) = unsolved.where(key:).find_each(&:close)

  # The arguments of a job can hold personal data, so they stay only while they can be used.
  def close = update!(closed_at: Time.current, job: nil)

  def retryable?
    self.class.unsolved.not_being_retried.exists?(id) && (job.present? || record.present? && record.retryable?)
  end

  # Says whether a new try started. The incident closes when it works.
  def try_again
    transaction do
      take_retry && (job ? retry_job : record&.try_again) || raise(ActiveRecord::Rollback)
    end
  end

  def label = I18n.t(kind, scope: "gestio.incidents.what", locale: :ca)

  private

  # One UPDATE, so two clicks start one try.
  def take_retry = self.class.unsolved.not_being_retried.where(id:).update_all(retried_at: Time.current) == 1

  def retry_job
    retried_job.enqueue
  rescue ActiveJob::DeserializationError => error
    raise unless error.cause.is_a?(ActiveRecord::RecordNotFound)
    # Nothing is left to do for a record that was deleted.
    close
  end

  # A job that limits how many run at once reads its arguments when it is enqueued, and Active Job
  # would unpack them only when it runs.
  def retried_job
    ActiveJob::Base.deserialize(job.merge("executions" => 0, "exception_executions" => {}, "scheduled_at" => nil)).tap do
      it.arguments = ActiveJob::Arguments.deserialize(job["arguments"])
      it.serialized_arguments = nil
    end
  end
end
