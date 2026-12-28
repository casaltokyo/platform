# A record that members have something to do about. See Task.ask.
module HasTasks
  extend ActiveSupport::Concern

  included do
    has_many :tasks, as: :subject, dependent: :destroy, inverse_of: :subject
  end

  # Called when a member marks one as done, in the same transaction.
  def task_done(task)
  end

  # Called when a member says that it was not done after all. False refuses, for what cannot go back.
  def task_taken_back(task) = true
end
