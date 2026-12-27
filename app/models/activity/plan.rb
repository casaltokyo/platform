# How an activity is prepared: its tasks, its budget, what to buy and who supplies it. A new one takes
# them from the manual of its series, unless its day has passed.
module Activity::Plan
  extend ActiveSupport::Concern

  include Planned
  include HasTasks

  included do
    after_create -> { take lacking(manual) }, if: :takes_manual?
    after_update -> { tasks.undone.where(kind: nil).find_each(&:follow_activity) }, if: :saved_change_to_starts_at?
  end

  def manual = series&.manual

  def pieces = [*tasks.reject(&:asked_by_application?), *super]

  # A task of the manual is here when it came from there. One of last year is, when the manual has told already
  # what there is to do.
  def has?(piece)
    case piece
    when ManualTask then tasks.any? { it.manual_task_id == piece.id || piece.same_work?(it) }
    when Task then takes_manual? && (came_from_manual?(piece) || manual.has?(piece))
    else super
    end
  end

  # The day of what has to be done so many days before.
  def day_before(days) = starts_at.to_date - days

  # Those who have a place once nobody else can sign up. Before that, or when nobody has one, as many as fit.
  def people_expected
    coming = Attendee.taking_places_in(self).count if takes_sign_ups? && (finished? || sign_up_state == :closed)
    coming&.nonzero? || places
  end

  private

  # Also when the manual has deleted it since. One of another series was never its own.
  def came_from_manual?(task) = task.manual_task_id.present? && !ManualTask.where.not(manual:).exists?(task.manual_task_id)

  def takes_manual? = !!manual && !!starts_at&.future?
end
