# How an activity is prepared: its tasks, its budget, what to buy and who supplies it. One of a series that has
# a manual takes them from there when it is created.
module Activity::Plan
  extend ActiveSupport::Concern

  include Planned
  include HasTasks

  included do
    after_create -> { take lacking(manual) }, if: -> { manual && starts_at&.future? }
    after_update -> { tasks.undone.where(kind: nil).find_each(&:follow_activity) }, if: :saved_change_to_starts_at?
  end

  def manual = series&.manual

  def pieces = [*tasks.reject(&:asked_by_application?), *super]

  # A task of the manual is here when it came from there. One of last year is, when the manual has told already
  # what there is to do.
  def has?(piece)
    case piece
    when ManualTask then tasks.any? { it.manual_task_id == piece.id || piece.same_work?(it) }
    when Task then !!manual && (piece.manual_task_id.present? || manual.has?(piece))
    else super
    end
  end

  # Those who have a place once nobody else can sign up, and until then as many as can come. Nil when nobody
  # knows.
  def people_expected
    coming = Attendee.taking_places_in(self).count if takes_sign_ups? && (finished? || sign_up_state == :closed)
    coming&.nonzero? || places
  end
end
