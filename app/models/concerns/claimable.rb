# A row for something that must happen. The row is saved with the change that asks for it, and a job
# only carries it out: jobs live in another database, and one could be lost.
#
# The table has the columns state, attempts, due_at and claimed_at. The model defines work, which can
# run twice without a second effect.
module Claimable
  extend ActiveSupport::Concern

  ATTEMPTS = 5
  ABANDONED_AFTER = 10.minutes

  ClaimLost = Class.new(StandardError)

  included do
    enum :state, %w[pending in_progress done failed].index_by(&:itself)
    attribute :due_at, default: -> { Time.current }

    has_many :incidents, as: :record, dependent: :destroy

    scope :due, -> { pending.where(due_at: ..Time.current) }
    scope :abandoned, -> { in_progress.where(claimed_at: ..ABANDONED_AFTER.ago) }
    scope :unfinished, -> { repeatable ? due.or(abandoned) : due }
    scope :retryable, -> { failed }

    # Set to false when the work must not happen twice. After a crash or an error nobody can know
    # whether it was done, so the board decides.
    class_attribute :repeatable, default: true

    # For rows whose jobs wait for each other: those behind the one that is being worked on are not late.
    class_attribute :one_at_a_time, default: false

    after_create_commit :carry_out_later, if: -> { pending? && due_at <= Time.current }
  end

  class_methods do
    # Called every minute. A model that sends many rows in one request overrides this, with claim,
    # finish and give_back, and carry_out_later, which would send each new row by itself.
    def carry_out_unfinished
      unfinished.find_each(&:carry_out_later) unless one_at_a_time && in_progress.where(claimed_at: ABANDONED_AFTER.ago..).exists?
    end

    def give_up_abandoned
      abandoned.find_each { it.give_back ApplicationGateway::Refused.because(:abandoned) } unless repeatable
    end

    def start_again(**changes) = update_all(state: "pending", attempts: 0, due_at: Time.current, updated_at: Time.current, **changes)

    def claim(limit:) = unfinished.order(:due_at).limit(limit).select(&:claim)
  end

  def carry_out_later = CarryOutJob.perform_later(self)

  def carry_out
    return unless claim

    begin
      work_and_finish
    rescue ClaimLost
      # It took so long that another worker has the row now.
    rescue => error
      give_back error
    end
  end

  # One UPDATE that repeats the conditions, so of two workers that read the same row one gets it.
  def claim
    now = Time.current
    taken = transaction do
      self.class.unfinished.where(id:).update_all(["state = 'in_progress', claimed_at = ?, attempts = attempts + 1, updated_at = ?", now, now]).tap { reload if it == 1 }
    end
    return false unless taken == 1
    return true if attempts <= ATTEMPTS

    give_back ApplicationGateway::Refused.because(:abandoned)
    false
  end

  def finish
    finish!
  rescue ClaimLost
    # As above.
  end

  # Raises ClaimLost, to undo what was written in one transaction with the end of the work.
  def finish!(**changes)
    settle(state: "done", **changes)
    # An error here must not repeat work that is done.
    Rails.error.handle { Incident.solve key: incident_key }
  end

  # Another try later, or an incident when no more tries would help.
  def give_back(error)
    if error.is_a?(ApplicationGateway::Refused) || attempts >= ATTEMPTS || !repeatable
      transaction do
        settle state: "failed"
        Incident.leave error, key: incident_key, kind: incident_kind, record: self
      end
    else
      settle state: "pending", due_at: (attempts**2).minutes.from_now
      logger.warn "#{incident_key} failed #{attempts} times: #{Incident.describe error}"
    end
  rescue ClaimLost
    # As above.
  end

  def retryable? = self.class.retryable.exists?(id)

  # Says whether there was something to start.
  def try_again
    restarted = self.class.retryable.where(id:).start_again == 1
    reload.carry_out_later if restarted
    restarted
  end

  private

  def work_and_finish
    work
    finish!
  end

  def settle(**changes)
    settled = self.class.in_progress.where(id:, claimed_at:).update_all(updated_at: Time.current, **changes)
    raise ClaimLost if settled.zero?
    reload
  end

  def incident_key = "#{model_name.name}/#{id}"

  # Its name for the board is in gestio.incidents.what.
  def incident_kind = model_name.singular
end
