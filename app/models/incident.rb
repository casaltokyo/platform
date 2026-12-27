# Something that failed for good and waits for the board. The same failure again adds to the
# incident that is still open.
class Incident < ApplicationRecord
  belongs_to :record, polymorphic: true, optional: true
  has_many :board_notices, as: :subject, dependent: :delete_all

  scope :unsolved, -> { where(closed_at: nil) }

  after_create { board_notices.create! kind: "incident" }

  # Either record or job says what to try again.
  def self.leave(error, key:, kind:, record: nil, job: nil)
    Rails.error.report error, handled: true
    own_words = error.is_a?(ApplicationGateway::Refused) || error.is_a?(ApplicationGateway::Unavailable)
    reason = (own_words ? error.message : "#{error.class}: #{error.message}").truncate(500)

    transaction do
      incident = unsolved.find_or_initialize_by(key:)
      incident.update! kind:, record:, job:, reason:, retried_at: nil, times: incident.times + 1
    end
  end

  def self.solve(key:) = unsolved.where(key:).find_each(&:close)

  # The arguments of a job can hold personal data, so they stay only while they can be used.
  def close = update!(closed_at: Time.current, job: nil)

  def retryable? = closed_at.nil? && (job.present? || record.present? && record.retryable?)

  # The incident closes when the new try works.
  def try_again
    update! retried_at: Time.current
    return record.try_again unless job

    ActiveJob::Base.deserialize(job.merge("executions" => 0, "exception_executions" => {}, "scheduled_at" => nil)).enqueue
  end

  def label = I18n.t(kind, scope: "gestio.incidents.what", locale: :ca)
end
