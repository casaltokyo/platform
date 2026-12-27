# What is asked of an activity once it is over. See Recap.
module Activity::Reported
  extend ActiveSupport::Concern

  included do
    has_one :recap, dependent: :destroy, inverse_of: :activity

    scope :waiting_for_recap, -> {
      where(kind_name: Activity::Kind.names(&:recap?), ends_at: Recap::ASKED_WITHIN.ago..Time.current).not_cancelled.where.not(announced_at: nil)
        .where.missing(:recap).where.not(id: Task.where(subject_type: "Activity", kind: Recap::TASK).select(:subject_id))
    }

    # One that is put off is asked about again when it has been held.
    after_update -> { tasks.where(kind: Recap::TASK).destroy_all }, if: -> { saved_change_to_ends_at? && !over? && recap.nil? }
  end

  # Something happened, and there is something to say of it.
  def over? = finished? && !cancelled?

  def current_responsible = [responsible, second_responsible].compact.find(&:current?)

  # What asked for a recap that is written is done.
  def task_taken_back(task) = task.kind != Recap::TASK || recap.nil?
end
