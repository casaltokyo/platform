require "test_helper"
require "support/sample_expenses"

class Expense::TotalsTest < ActiveSupport::TestCase
  include SampleExpenses

  setup do
    Expense.delete_all
    # Around 1 April and 1 October 2026.
    {"2026-03-31" => 1, "2026-04-01" => 10, "2026-09-30" => 100, "2026-10-01" => 1_000}.each { |day, total| approved issued_on: Date.parse(day), total: }
  end

  test "the year of the grant and that of the Casal have other totals" do
    assert_equal [111, 1_000], [2025, 2026].map { totals(GrantYear.beginning_in(it)).whole.total }
    assert_equal [1, 1_110], [2025, 2026].map { totals(CasalYear.new(year: it)).whole.total }
  end

  test "each line and each activity has its own" do
    approved activity_choice: "adult_classes", total: 5, issued_on: Date.new(2026, 10, 5), left_out_because: "Propines"
    sums = totals(grant_years(:year_2026))

    assert_equal [["L1", 1_000, 1_000], ["L2", 0, 0], ["L3", 5, 0], ["L4", 0, 0]], sums.by_line.map { [it.name, it.total, it.to_grant] }
    assert_equal [[activities(:running), 1_000], [activities(:adult_classes), 5]], sums.by_activity.map { [it.name, it.total] }
  end

  test "a receipt split over two activities is counted once" do
    path = draw(60, 40)
    {"running" => 600, "adult_classes" => 500}.each do |activity_choice, charged_to_activity|
      approved upload(path), activity_choice:, charged_to_activity:, total: 1_100, issued_on: Date.new(2026, 10, 5)
    end
    sums = totals(grant_years(:year_2026))

    assert_equal [2_100, 2_100], [sums.whole.total, sums.whole.to_grant]
    assert_equal [["L1", 1_600], ["L3", 500]], sums.by_line.select { it.total.positive? }.map { [it.name, it.total] }
  end

  test "one that nobody has approved is told apart" do
    sent total: 7, issued_on: Date.new(2026, 10, 5)
    sums = totals(grant_years(:year_2026))

    assert_equal [1_000, 7, 1], [sums.whole.total, sums.waiting.total, sums.waiting.count]
  end

  test "what another entity paid counts for the grant, and is in no sum of the Casal" do
    expense = sent_from_outside(total: 300, issued_on: Date.new(2026, 10, 5))
    assert expense.approve(by: members(:bernat), seen: expense.version, activity_choice: "adult_classes", charged_to_grant: 200)

    sent_from_outside(total: 70).tap { it.correct by: members(:bernat), seen: it.version, activity_choice: "running" }
    grant = totals(grant_years(:year_2026))
    assert_equal 70, grant.waiting.spent
    assert_equal [1_000, 300, 1_200, 2], grant.whole.then { [it.total, it.outside, it.to_grant, it.count] }
    assert_equal [["L1", 1_000, 0, 1_000], ["L3", 0, 300, 200]], grant.by_line.select { it.count.positive? }.map { [it.name, it.total, it.outside, it.to_grant] }
    assert_equal [[activities(:running), 1_000, 0], [activities(:adult_classes), 0, 300]], grant.by_activity.map { [it.name, it.total, it.outside] }
    assert_equal [1_110, 0, 3], totals(CasalYear.new(year: 2026)).whole.then { [it.total, it.outside, it.count] }
  end

  private

  def totals(year) = Expense::Totals.new(year.expenses)
end
