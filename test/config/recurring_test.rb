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
end
