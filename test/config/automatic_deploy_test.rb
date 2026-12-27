require "test_helper"
require "open3"

# What GitHub does with the workflow cannot run here: who may start it is read, and its commands run
# with stand-ins.
class AutomaticDeployTest < ActiveSupport::TestCase
  WORKFLOWS = %w[ci deploy first_boot].index_with { YAML.load_file(Rails.root.join(".github/workflows/#{it}.yml")) }
  JOB = WORKFLOWS["deploy"].dig("jobs", "deploy")
  STEPS = JOB["steps"].index_by { it["name"] }

  test "only checks that passed for a push to our own main start it" do
    # YAML reads the key `on` as true.
    assert_equal({"workflow_run" => {"workflows" => [WORKFLOWS["ci"]["name"]], "branches" => ["main"], "types" => ["completed"]}}, WORKFLOWS["deploy"][true])
    assert_equal [
      "github.event.workflow_run.conclusion == 'success'",
      "github.event.workflow_run.event == 'push'",
      "github.event.workflow_run.head_branch == 'main'",
      "github.event.workflow_run.head_repository.full_name == github.repository"
    ], JOB["if"].split(" && ")
  end

  test "it waits for a first boot, and a first boot for it, and none that waits is dropped" do
    assert_equal({"group" => "deploy", "cancel-in-progress" => false, "queue" => "max"}, JOB["concurrency"])
    assert_equal JOB["concurrency"], WORKFLOWS["first_boot"].dig("jobs", "first_boot", "concurrency")
  end

  test "it may save the cache of the image, and does not stop when it cannot" do
    assert_equal "write", JOB["cache-mode"]
    assert_includes Rails.root.join("config/deploy.yml").read, "options: mode=max,ignore-error=true"
  end

  test "what was checked is deployed, and only while it is the newest" do
    assert_equal "${{ github.event.workflow_run.head_sha }}", STEPS["Check out the code"].dig("with", "ref")
    after = JOB["steps"].drop_while { it["id"] != "main" }.drop(1)
    assert_includes after, STEPS["Deploy"]
    assert_equal ["steps.main.outputs.deploy"], after.pluck("if").uniq

    step = STEPS["See whether main has moved on"]
    assert_equal({"CHECKED" => "${{ github.event.workflow_run.head_sha }}", "GH_TOKEN" => "${{ github.token }}"}, step["env"])
    assert_includes step["run"], 'gh api "repos/$GITHUB_REPOSITORY/commits/main" --jq .sha'
    assert_equal ["deploy=true\n", ""], run_step("See whether main has moved on", {"CHECKED" => "abc"}, {"gh" => "echo abc"})
    result, output = run_step("See whether main has moved on", {"CHECKED" => "abc"}, {"gh" => "echo def"})
    assert_empty result
    assert_includes output, "Nothing was deployed"
  end

  test "every deploy renews the copies, and never creates or restores a database" do
    assert_equal ["./.github/actions/first_boot", {"no_database" => "stop"}], STEPS["Deploy"].values_at("uses", "with")
  end

  test "a problem that the live site shows is in the run" do
    assert_equal "::notice::All good.", run_step("Check what Cloudflare stores", {}, {"bundle" => "echo x; echo All good."}).last.lines(chomp: true).last

    _, output = run_step("Check what Cloudflare stores", {}, {"bundle" => "echo /calendari is not stored; exit 1"}, succeeds: false)
    assert_equal "/calendari is not stored\n", output
  end

  test "without its key, Cloudflare is skipped and the run says so" do
    _, output = run_step("Send Cloudflare its settings", {"CLOUDFLARE_DEPLOY_TOKEN" => ""}, {"sudo" => "exit 1"})

    assert_match(/\A::notice::Skipped: .*CLOUDFLARE_DEPLOY_TOKEN/, output)
  end

  test "only the step that sends the settings has the key for them" do
    assert_equal ["Send Cloudflare its settings"], JOB["steps"].select { it.to_s.include? "secrets.CLOUDFLARE" }.pluck("name")
    assert_equal 1, WORKFLOWS.values.sum { it.to_s.scan("secrets.CLOUDFLARE").size }
    assert_operator STEPS.keys.index("Deploy"), :<, STEPS.keys.index("Send Cloudflare its settings")
    assert_operator STEPS.keys.index("Send Cloudflare its settings"), :<, STEPS.keys.index("Check what Cloudflare stores")
  end

  private

  # What it wrote for the steps after it, and what it printed.
  def run_step(name, variables, programs, succeeds: true)
    Dir.mktmpdir do |folder|
      programs.each { |program, script| File.write File.join(folder, program), "#!/bin/bash\n#{script}\n", perm: 0o755 }
      results = File.join(folder, "results")
      FileUtils.touch results
      output, status = Open3.capture2e({"PATH" => "#{folder}:#{ENV["PATH"]}", "GITHUB_OUTPUT" => results, "GITHUB_REPOSITORY" => "a/b", **variables}, "bash", "-e", "-c", STEPS[name].fetch("run"), chdir: Rails.root.to_s)
      assert_equal succeeds, status.success?, output
      [File.read(results), output]
    end
  end
end
