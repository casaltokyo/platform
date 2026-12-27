require "test_helper"
require "fugit"

class RecurringTest < ActiveSupport::TestCase
  TASKS = YAML.load_file(Rails.root.join("config/recurring.yml")).fetch("production")

  test "every recurring job exists and has a schedule" do
    jobs = TASKS.values.select { it.key? "class" }

    assert_operator jobs.size, :>=, 2
    jobs.each do |job|
      assert_operator job["class"].constantize, :<, ApplicationJob
      assert_kind_of Fugit::Cron, Fugit.parse(job["schedule"])
    end
  end

  test "unfinished work is looked for every minute" do
    task = TASKS.fetch("unfinished_work")

    assert_equal ["UnfinishedWorkJob", "* * * * *"], [task["class"], Fugit.parse(task["schedule"]).to_cron_s]
  end

  test "the figures of the queue leave every minute, also when the other workers are stuck" do
    task = TASKS.fetch("queue_figures")

    assert_equal ["QueueFiguresJob", "* * * * *"], [task["class"], Fugit.parse(task["schedule"]).to_cron_s]
    workers = YAML.load_file(Rails.root.join("config/queue.yml"), aliases: true).dig("production", "workers")
    assert_includes workers.pluck("queues"), task["queue"]
    assert_empty TASKS.except("queue_figures").values.select { it["queue"] == task["queue"] }
  end

  test "the year in the footer changes with the new year in Tokyo" do
    task = TASKS.fetch("year_of_the_footer")
    new_year = Time.zone.local(2028, 1, 1)
    assert_equal new_year, Fugit.parse(task["schedule"]).next_time(new_year - 1.month).to_t

    EdgePurge.delete_all
    SolidQueue::RecurringJob.perform_now task["command"]
    assert_equal ["site"], EdgePurge.pluck(:tag)
  end
end
