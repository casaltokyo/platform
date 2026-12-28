require "test_helper"

class TaskNoticesJobTest < ActiveJob::TestCase
  setup { @task = Task.create!(name: "Comprar castanyes", due_on: Date.tomorrow) }

  test "a task is told on its day, once for each day that it is for" do
    TaskNoticesJob.perform_now
    assert_empty told

    travel 1.day
    2.times { TaskNoticesJob.perform_now }
    assert_equal ["task_due"], told
    assert_equal Time.current.to_i, @task.reload.told_at.to_i

    @task.update! due_on: Date.tomorrow
    travel 1.day
    TaskNoticesJob.perform_now
    assert_equal ["task_due"] * 2, told
  end

  test "one that is done by the time that its turn comes is not told" do
    travel 1.day
    found = Task.find(@task.id)
    @task.finish by: members(:anna)
    found.tell
    assert_empty told
  end

  test "one that moves to another day at that moment is told on the new one" do
    travel 1.day
    found = Task.find(@task.id)
    @task.update! due_on: 2.days.from_now
    found.tell
    assert_empty told
    assert_nil @task.reload.told_at
  end

  private

  def told = @task.board_notices.pluck(:kind)
end
