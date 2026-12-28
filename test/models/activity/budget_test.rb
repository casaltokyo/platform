require "test_helper"
require "support/sample_expenses"

class Activity::BudgetTest < ActiveSupport::TestCase
  include SampleExpenses

  setup do
    @activity = activity_on(Date.new(2026, 11, 20), "Castanyada petita")
    @activity.budget_lines.create! name: "Menjar", price: 500, quantity: 4
    @activity.budget_lines.create! name: "Local"
  end

  test "what was spent stands next to what was planned, by the name of the line" do
    spend 1_500, budget_line: "MENJAR"
    spend 1_000, budget_line: "menjar ", charged_to_activity: 700
    spend 300, budget_line: "Flors"
    spend 40

    assert_equal [["Menjar", 2_000, 2_200, true], ["Local", nil, 0, false], ["Flors", nil, 300, false]], budget.rows.map { [it.name, it.planned, it.spent, it.over?] }
    assert_equal [2_000, 2_540, true], [budget.planned, budget.spent, budget.unpriced?]
    assert_equal [40], budget.unplaced.map(&:total)
  end

  test "an expense that waits is told apart, and one of another activity or entity does not count" do
    sent activity_choice: @activity.id, total: 900
    approved total: 10
    from_outside = sent_from_outside
    assert from_outside.approve(by: members(:anna), seen: from_outside.version, activity_choice: @activity.id, budget_line: "Menjar")

    assert_equal [0, [900], []], [budget.spent, budget.waiting.map(&:total), budget.unplaced]
  end

  test "a line that changes its name keeps its expenses, and a form of them that is open is old" do
    expense = spend 100, budget_line: "menjar"
    other = approved budget_line: "Menjar"
    version = expense.version
    @activity.budget_lines.find_by!(name: "Menjar").update! name: "Menjar i beure"

    assert_equal ["Menjar i beure", "Menjar"], [expense.reload.budget_line, other.reload.budget_line]
    assert_equal 100, budget.rows.first.spent
    assert_raises(Expense::Conflict) { expense.correct by: members(:anna), seen: version, budget_line: "Menjar" }
  end

  private

  def budget = Activity::Budget.new(Activity.find(@activity.id))
  def spend(total, **) = approved(activity_choice: @activity.id, total:, **)
end
