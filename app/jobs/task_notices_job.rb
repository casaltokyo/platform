# Tells the board of the tasks that are due, in the hours in which somebody can do them.
class TaskNoticesJob < ApplicationJob
  def perform = Task.due_and_untold.first_due_first.each(&:tell)
end
