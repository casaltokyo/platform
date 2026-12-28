require "test_helper"
require "open3"

# What GitHub does with the workflow cannot run here: its commands run with stand-ins.
class CiTest < ActiveSupport::TestCase
  STEPS = YAML.load_file(Rails.root.join(".github/workflows/ci.yml")).dig("jobs", "ci", "steps")
  STEP = STEPS.find { it["id"] == "tested" }
  PASSED = "echo .github/workflows/ci.yml pull_request success"

  test "the tests are left out only when a pull request passed with the same code" do
    assert_equal ["already=true"], results(records: "echo 1", run: PASSED)
    assert_equal ["already=true"], results(records: "echo 1 2", run: "[[ $2 = */1 ]] && exit 1; #{PASSED}")
    assert_empty results(records: "echo", run: PASSED)
    assert_empty results(event: "pull_request", records: "echo 1", run: PASSED)
  end

  test "a run that failed when it was repeated, or of another workflow, is no proof" do
    [".github/workflows/ci.yml pull_request failure", ".github/workflows/ci.yml pull_request", ".github/workflows/other.yml pull_request success"].each do |answer|
      assert_empty results(records: "echo 1", run: "echo #{answer}")
    end
  end

  test "an error of GitHub is no proof" do
    error = %q(echo '{"message": "Not Found"}'; exit 1)

    assert_empty results(records: error, run: PASSED)
    assert_empty results(records: "echo 1", run: error)
  end

  test "a pull request leaves its record only after the tests" do
    names = STEPS.pluck("name")
    record = STEPS.find { it.dig("with", "name").to_s.start_with? "tested-" }

    assert_operator names.index("Run every check and test"), :<, names.index(record["name"])
    assert_equal "github.event_name == 'pull_request'", record["if"]
  end

  private

  # What the step wrote for the steps after it, without the name of the code.
  def results(records:, run:, event: "push")
    Dir.mktmpdir do |folder|
      File.write File.join(folder, "gh"), "#!/bin/bash\nif [[ $2 = *artifacts* ]]; then #{records}; else #{run}; fi\n", perm: 0o755
      results = File.join(folder, "results")
      environment = {"PATH" => "#{folder}:#{ENV["PATH"]}", "GITHUB_EVENT_NAME" => event, "GITHUB_OUTPUT" => results, "GITHUB_REPOSITORY" => "a/b"}
      output, status = Open3.capture2e(environment, "bash", "-e", "-c", STEP.fetch("run"), chdir: Rails.root.to_s)
      assert_predicate status, :success?, output
      File.readlines(results, chomp: true).grep_v(/\Acode=\h{40}\z/)
    end
  end
end
