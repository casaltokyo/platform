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

    assert_equal ["anthropic/claude-opus-5.6", *["anthropic/claude-sonnet-5.6"] * 4], asked.pluck(:model)
    assert_equal [%w[text], %w[image_url text], %w[file text], %w[text], %w[text]], asked.map { it[:messages].last[:content].pluck(:type) }
    assert_includes asked.first.to_s, "カスタニャーダ"
    assert_not_includes asked.first.to_s, "Nota de la junta"
    assert_equal 5, output.scan("$0.01").size
    assert_includes output, "anthropic/claude-sonnet-5.6, by Prova"
    assert_includes output, "\"registration_number\": \"T1234567890123\""
    assert_not Rails.configuration.x.live_services
  end

  test "try fails when a call does, and goes on with the others" do
    stub_request(:post, OpenRouterGateway::ADDRESS).to_return(status: 404, body: "{}")
    output = with_keys(openrouter_api_key: "key") { capture_io { assert_raises(SystemExit) { Rake::Task["assistant:try"].execute } } }

    assert_equal 5, output.first.scan("FAILED").size
    assert_equal "Not everything worked.\n", output.last
  end

  test "try without a key asks nothing, and never the stand-in" do
    output = with_keys { capture_io { assert_raises(SystemExit) { Rake::Task["assistant:try"].execute } } }

    assert_includes output.last, "openrouter_api_key"
    assert_empty Fake::OpenRouterGateway.sent
  end

  test "try with the address of a page translates it, and prints it next to what is published today" do
    asked = stub_request(:post, OpenRouterGateway::ADDRESS).to_return { |request| {body: Fake::OpenRouterGateway.new.send(:post, JSON.parse(request.body, symbolize_names: true)).to_json} }
    output = with_keys(openrouter_api_key: "key") { capture_io { assert_no_difference(-> { Edition.count }) { try_with "/blog/calcotada" } } }.first

    assert_requested asked, times: 1
    ["/blog/calcotada into Japanese", "$0.01", "-- text_0_body\n<p>Porta un davantal.</p>\n\n<p>[Japanese] Porta un davantal.</p>", "== Published today\nカルソッツパーティー\n<p>エプロンをお持ちください。</p>"].each { assert_includes output, it }
  end

  test "try translates a page in Japanese that has no Catalan yet" do
    stub_request(:post, OpenRouterGateway::ADDRESS).to_return { |request| {body: Fake::OpenRouterGateway.new.send(:post, JSON.parse(request.body, symbolize_names: true)).to_json} }
    output = with_keys(openrouter_api_key: "key") { capture_io { try_with posts(:only_japanese).path } }.first
    ["into Catalan", "== Published today\nNothing"].each { assert_includes output, it }
  end

  test "try with an address where nothing is raises, and one that is refused fails" do
    with_keys(openrouter_api_key: "key") { assert_raises(ArgumentError) { try_with "/res" } }
    stub_request(:post, OpenRouterGateway::ADDRESS).to_return(status: 404, body: "{}")
    output = with_keys(openrouter_api_key: "key") { capture_io { assert_raises(SystemExit) { try_with "/blog/calcotada" } } }
    assert_includes output.first, "FAILED"
  end

  test "try sends nothing of a page that visitors cannot read" do
    posts(:calcotada).update! hidden_at: Time.current
    with_keys(openrouter_api_key: "key") { assert_raises(ArgumentError, match: /cannot read/) { try_with "/blog/calcotada" } }
    assert_not_requested :post, OpenRouterGateway::ADDRESS
  end

  test "try sends nothing of a legal text" do
    with_keys(openrouter_api_key: "key") { assert_raises(ArgumentError, match: /does not translate/) { try_with "/privacitat" } }
    assert_not_requested :post, OpenRouterGateway::ADDRESS
  end

  test "load_glossary loads the file of the repository and says how many it added" do
    GlossaryEntry.delete_all
    assert_match(/\AAdded \d+ words\.\n\z/, capture_io { Rake::Task["assistant:load_glossary"].execute }.first)
  end

  private

  def try_with(path) = Rake::Task["assistant:try"].then { it.execute Rake::TaskArguments.new(it.arg_names, [path]) }
end
