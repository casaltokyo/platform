require "test_helper"

class ManualSourceTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  LINK = "https://docs.google.com/spreadsheets/d/1AbCdEfGhIjKl/edit?gid=0#gid=0"

  setup do
    @manual = manuals(:winter_dinner)
    @anna = members(:anna)
  end

  test "a link says which file it is, and any other link is refused" do
    {LINK => ["spreadsheet", "1AbCdEfGhIjKl"], " https://docs.google.com/document/u/1/d/1AbC_-EfGhIjKl " => ["document", "1AbC_-EfGhIjKl"]}.each do |link, expected|
      source = @manual.sources.new(link:)
      assert_predicate source, :valid?
      assert_equal expected, [source.file_kind, source.file_id]
    end
    ["", "https://docs.google.com/presentation/d/1AbCdEfGhIjKl/edit", "https://example.com/?x=#{LINK}", "https://docs.google.com.example.com/document/d/1AbCdEfGhIjKl", "https://drive.google.com/drive/folders/1AbCdEfGhIjKl"].each do |link|
      assert_not_predicate @manual.sources.new(link:), :valid?, link
    end
  end

  test "of a file with sign-ups and a budget, when only the budget is ticked nothing of the sign-ups is read or sent" do
    source = opened
    assert_equal ["tabs", nil, []], [source.stage, source.text, source.picked]
    assert_equal [:list], Fake::GoogleTabsGateway.sent.pluck(:call)

    perform_enqueued_jobs { assert source.pick(["0", "unknown"]) }
    assert_equal [["0"]], Fake::GoogleTabsGateway.sent.filter_map { it[:tabs] }
    assert_match(/\A## Tasques i pressupost\nDos mesos abans/, source.reload.text)
    assert_empty Fake::OpenRouterGateway.sent

    perform_enqueued_jobs { assert source.send_text("#{source.text}\r\nI res més") }
    question = Fake::OpenRouterGateway.sent.sole[:question].to_json
    assert_includes question, "Reservar el parc"
    assert_includes question, "I res més"
    assert_not_includes question, '\\r'
    ["Inscripcions", "Persona Inventada"].each { assert_not_includes question, it }
    assert_equal "google-vertex", Fake::OpenRouterGateway.sent.sole[:question].dig(:provider, :only).sole
  end

  test "without a tab nothing is read, and tabs are chosen once" do
    source = opened
    assert_not source.pick([])
    assert_not source.pick(["unknown"])
    assert_equal "tabs", source.reload.stage
    assert source.pick(["0"])
    assert_not source.pick(["1"])
    assert_equal ["0"], source.reload.picked
  end

  test "a text that is empty or too long is not sent, nor one twice" do
    source = checked
    assert_no_enqueued_jobs do
      [" ", "a" * 60_001].each do |text|
        typed = ManualSource.find(source.id)
        assert_not typed.send_text(text)
        assert_predicate typed.errors[:text], :any?
      end
    end
    assert source.send_text("a" * 60_000)
    assert_equal "asking", source.stage
    assert_not source.send_text("b")
    assert_equal 1, source.proposals.count
  end

  test "what a member leaves ticked goes into the manual, and the text of the file does not stay" do
    source = answered
    assert_equal %w[tasks-0 tasks-1 budget-0 shopping-0 suppliers-0], source.contents.pieces.keys
    before = @manual.notes
    assert_difference [-> { @manual.manual_tasks.count }, -> { @manual.suppliers.count }], 1 do
      assert_no_difference -> { @manual.budget_lines.count } do
        assert source.accept(%w[tasks-0 suppliers-0 notes], by: @anna)
      end
    end
    assert_equal [60, "Per telèfon."], @manual.manual_tasks.find_by!(name: "Reservar el parc").then { [it.days_before, it.details] }
    assert_equal [before, "El parc tanca a les cinc."].compact.join("\n\n"), @manual.reload.notes
    assert_empty [*ManualSource.where(id: source.id), *Proposal.where(record_type: "ManualSource")]
  end

  test "a draft is accepted once" do
    source = answered
    other = ManualSource.find(source.id)
    assert source.accept(%w[tasks-0], by: @anna)
    assert_raises(ActiveRecord::RecordNotFound) { other.accept(%w[tasks-1], by: @anna) }
    assert_not @manual.manual_tasks.exists?(name: "Comprar castanyes")
  end

  test "what the manual has already stays, and what cannot be kept is left out" do
    kept = @manual.budget_lines.first
    source = answered(
      tasks: [{name: "Avisar", days_before: 5, role: "", details: ""}, {name: "avisar", days_before: 5, role: "", details: "Dos cops"}, {name: "Impossible", days_before: 9_000, role: "", details: ""}],
      budget: [{name: kept.name.upcase, price: 1, quantity: 1, note: ""}, {name: "Gots", price: -5, quantity: 0, note: "De paper"}],
      shopping: [{name: "Gots", quantity: nil, unit: "", people: 40, note: ""}],
      suppliers: [{name: "Botiga", supplies: "", phone: "no en té", email_address: "cap", link: "javascript:alert(1)", note: ""}]
    )
    contents = source.contents
    assert_equal %w[tasks-0 tasks-1 budget-0 budget-1 shopping-0 suppliers-0], contents.pieces.keys
    assert_equal ["budget-0"], contents.pieces.reject { |_, piece| contents.new?(piece) }.keys

    assert source.accept(contents.pieces.keys, by: @anna)
    assert_equal 1, @manual.manual_tasks.where(name: %w[Avisar avisar]).count
    assert_equal kept.price, kept.reload.price
    assert_equal [nil, 1, "De paper"], @manual.budget_lines.find_by!(name: "Gots").then { [it.price, it.quantity, it.note] }
    assert_equal [nil, nil, nil, nil], @manual.shopping_items.find_by!(name: "Gots").then { [it.quantity, it.people, it.unit, it.note] }
    assert_equal [nil, nil, nil], @manual.suppliers.find_by!(name: "Botiga").then { [it.phone, it.email_address, it.link] }
  end

  test "when the assistant fails, or the activity has another name by now, the same text can be sent again" do
    Fake::OpenRouterGateway.fail_with ApplicationGateway::Refused.new("No")
    source = checked
    perform_enqueued_jobs { source.send_text "Reservar" }
    assert_equal "text", source.reload.stage
    Fake::OpenRouterGateway.fail_with nil
    perform_enqueued_jobs { assert source.send_text("Reservar") }
    assert_equal "answered", source.reload.stage

    @manual.series.update! name: "Un altre nom"
    source = ManualSource.find(source.id)
    assert_equal "text", source.stage
    assert_not source.accept(%w[tasks-0], by: @anna)
  end

  test "a file that was not shared can be tried again" do
    Fake::GoogleTabsGateway.fail_with ApplicationGateway::Refused.because(:google_not_shared)
    source = opened
    assert_equal "failed", source.stage
    Fake::GoogleTabsGateway.fail_with nil
    perform_enqueued_jobs { source.try_again }
    assert_equal "tabs", source.reload.stage
    assert_empty source.incidents.unsolved
  end

  test "what was read and nobody went on with is deleted after 30 days, with what was asked" do
    abandoned = answered
    travel 20.days
    recent = opened
    travel 11.days
    RetentionJob.perform_now
    assert_equal [recent.id], ManualSource.where(id: [abandoned, recent]).ids
    assert_not Proposal.exists?(record_type: "ManualSource", record_id: abandoned.id)
  end

  test "it asks for both keys" do
    assert_predicate ManualSource, :ready?
    on_the_server(google_service_account: "{}") { assert_not ManualSource.ready? }
    on_the_server(openrouter_api_key: "x") { assert_not ManualSource.ready? }
    on_the_server(google_service_account: "{}", openrouter_api_key: "x") { assert_predicate ManualSource, :ready? }
  end

  private

  def opened = perform_enqueued_jobs { @manual.sources.create!(link: LINK) }.then { ManualSource.order(:created_at).last }

  def checked = opened.tap { |source| perform_enqueued_jobs { source.pick ["0"] } }.reload

  def answered(**fields)
    Fake::OpenRouterGateway.answers["manual_draft"] = Fake::OpenRouterGateway::INVENTED["manual_draft"].merge(fields)
    checked.tap { |source| perform_enqueued_jobs { source.send_text source.text } }.then { ManualSource.find(it.id) }
  end
end
