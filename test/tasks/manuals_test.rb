require "test_helper"
require "rake"

class ManualsTaskTest < ActiveSupport::TestCase
  setup { Rails.application.load_tasks unless Rake::Task.task_defined?("manuals:load") }

  test "a file is loaded, and the task says how much of it was new" do
    Tempfile.create("manual.yml") do |file|
      file.write({"series" => "Festa de prova", "tasks" => [{"name" => "Avisar", "days_before" => "3"}]}.to_yaml)
      file.flush

      assert_output("Festa de prova: added 1 tasks, 0 budget, 0 shopping, 0 suppliers, 0 mails.\n") { load_file file.path }
      assert_output(/added 0 tasks/) { load_file file.path }
    end
  end

  private

  def load_file(path) = Rake::Task["manuals:load"].execute(Rake::TaskArguments.new([:path], [path]))
end
