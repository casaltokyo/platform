# When it is decided whether a course goes ahead. What is decided is written in its activity.
class CourseDecision < ApplicationRecord
  include PubliclyShown
  include Claimable

  WAIT_FOR_A_PUPIL = 10.minutes

  belongs_to :activity, inverse_of: :course_decision

  def edge_tags = activity.edge_tags

  private

  # The page says that it will be decided. A state is written without callbacks, and the activity does not always change.
  def settle(state:, **) = super.tap { EdgePurge.ask edge_tags unless state == "pending" }

  def work_and_finish
    activity.with_lock do
      if activity.waits_for_a_pupil? then settle state: "pending", attempts: 0, due_at: WAIT_FOR_A_PUPIL.from_now
      else
        activity.decide_whether_it_goes_ahead
        finish!
      end
    end
  end
end
