require "test_helper"
require "rake"

class AssistantTaskTest < ActiveSupport::TestCase
  setup { Rails.application.load_tasks unless Rake::Task.task_defined?("assistant:try") }

  test "try asks once for each kind and each kind of file, and prints model, provider, cost and answer" do
    Part[:expenses].switch_off
    GlossaryEntry.create! catalan: "panellets", japanese: "パナジェッツ", note: "Nota de la junta"
    asked = []
    stub_request(:post, OpenRouterGateway::ADDRESS).to_return do |request|
      asked << question = JSON.parse(request.body, symbolize_names: true)
      {body: Fake::OpenRouterGateway.new.send(:post, question).to_json}
    end
    output = with_keys(openrouter_api_key: "key") { capture_io { Rake::Task["assistant:try"].execute } }.first

    assert_equal %w[anthropic/claude-opus-5.6 anthropic/claude-sonnet-5.6 anthropic/claude-sonnet-5.6], asked.pluck(:model)
    assert_equal [%w[text], %w[image_url text], %w[file text]], asked.map { it[:messages].last[:content].pluck(:type) }
    assert_includes asked.first.to_s, "カスタニャーダ"
    assert_not_includes asked.first.to_s, "Nota de la junta"
    assert_equal 3, output.scan("$0.01").size
    assert_includes output, "anthropic/claude-sonnet-5.6, by Prova"
    assert_includes output, "\"registration_number\": \"T1234567890123\""
    assert_not Rails.configuration.x.live_services
  end

  test "try fails when a call does, and goes on with the others" do
    stub_request(:post, OpenRouterGateway::ADDRESS).to_return(status: 404, body: "{}")
    output = with_keys(openrouter_api_key: "key") { capture_io { assert_raises(SystemExit) { Rake::Task["assistant:try"].execute } } }

    assert_equal 3, output.first.scan("FAILED").size
    assert_equal "Not everything worked.\n", output.last
  end

  test "try without a key asks nothing, and never the stand-in" do
    output = with_keys { capture_io { assert_raises(SystemExit) { Rake::Task["assistant:try"].execute } } }

    assert_includes output.last, "openrouter_api_key"
    assert_empty Fake::OpenRouterGateway.sent
  end

  test "load_glossary loads the file of the repository and says how many it added" do
    GlossaryEntry.delete_all
    assert_match(/\AAdded \d+ words\.\n\z/, capture_io { Rake::Task["assistant:load_glossary"].execute }.first)
  end
end
