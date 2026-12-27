require "test_helper"
require "support/sample_expenses"
require "support/query_count"

class Expense::WarningsTest < ActiveSupport::TestCase
  include QueryCount
  include SampleExpenses

  test "nothing to say about an expense in order" do
    assert_empty warnings(in_order)
  end

  test "a receipt of 2 October in the grant year before" do
    GrantYear.beginning_in 2025
    expense = in_order(issued_on: Date.new(2026, 10, 2))
    assert_empty warnings(expense)

    expense.correct by: members(:anna), seen: expense.version, grant_year_id: GrantYear.beginning_in(2025).id
    assert_equal [:outside_period], warnings(expense)
    assert_equal({date: Date.new(2026, 10, 2), year: "2025-26"}, expense.warnings.sole.details)
  end

  test "a payment before the grant year began, and not one after it ended" do
    GrantYear.beginning_in 2025
    assert_equal [:outside_period], warnings(in_order(issued_on: Date.new(2026, 10, 2), paid_on: Date.new(2026, 9, 28)))
    assert_empty warnings(in_order(issued_on: Date.new(2026, 9, 30), paid_on: Date.new(2026, 10, 15)))
  end

  test "no receipt" do
    assert_equal [:no_receipt], warnings(in_order(file: nil))
  end

  test "no number of the receipt nor of the shop" do
    assert_equal [:no_number], warnings(in_order(number: nil))
    assert_empty warnings(in_order(number: nil, tax_id: "T1234567890123", issued_on: Date.new(2026, 11, 21)))
  end

  test "several receipts in one expense" do
    assert_equal [:several_receipts], warnings(in_order(several_receipts: true))
  end

  test "more charged than the receipt says" do
    Fake::OpenRouterGateway.answers["receipt_reading"] = answer(total: 1_000)
    expense = read_by_assistant { draft(receipt(60, 40)) }
    expense.submit(seen: expense.version, **filled(total: 1_100, note: "Per a la reunió"))
    expense.correct by: members(:anna), seen: expense.version, number: "R-1"
    assert_equal [:overcharged], warnings(expense)
    assert_equal({charged: 1_100, read: 1_000}, expense.warnings.sole.details)

    expense.correct by: members(:anna), seen: expense.version, total: 1_000
    assert_empty warnings(expense)
  end

  test "one receipt charged to two activities for more than it is" do
    path = draw(60, 40)
    first = in_order(file: upload(path), charged_to_activity: 600)
    second = in_order(file: upload(path), activity_choice: "adult_classes", charged_to_activity: 500)
    assert_equal [:duplicate], warnings(second)

    second.correct by: members(:anna), seen: second.version, charged_to_activity: 501
    assert_equal %i[overcharged duplicate], warnings(second)
    assert_equal %i[overcharged duplicate], warnings(first)
  end

  test "an individual class" do
    assert_equal [:individual_class], warnings(in_order(activity_choice: "adult_classes", description: "Classes particulars de català"))
    assert_empty warnings(in_order(activity_choice: "adult_classes", description: "Classes de català en grup", issued_on: Date.new(2026, 11, 21)))
    assert_empty warnings(in_order(description: "Bosses individuals de te", issued_on: Date.new(2026, 11, 22)))
  end

  test "nobody says what a purchase has to do with its activity" do
    activity = activity_on(Date.new(2026, 10, 20), "Castanyada")
    assert_equal [:unexplained], warnings(in_order(activity_choice: activity.id, issued_on: Date.new(2026, 11, 20), note: nil))
    assert_empty warnings(in_order(activity_choice: activity.id, issued_on: Date.new(2026, 11, 19), note: nil))

    later = activity_on(Date.new(2026, 11, 5), "Sopar de tardor")
    assert_equal [:unexplained], warnings(in_order(activity_choice: later.id, issued_on: Date.new(2026, 10, 5), note: nil))
    assert_empty warnings(in_order(activity_choice: later.id, issued_on: Date.new(2026, 10, 6), note: nil))
    assert_empty warnings(in_order(activity_choice: activity.id, issued_on: Date.new(2026, 11, 21), note: "Els gots que es van trencar"))
  end

  test "what runs the Casal needs a note or a line of the budget" do
    assert_equal [:unexplained], warnings(in_order(note: nil))
    assert_empty warnings(in_order(note: nil, budget_line: "Material d'oficina", issued_on: Date.new(2026, 11, 21)))
  end

  test "the same receipt twice, by its file or by its date and total" do
    path = draw(60, 40)
    first = in_order(file: upload(path))
    same_file = in_order(file: upload(path), issued_on: Date.new(2026, 11, 21))
    same_sum = in_order

    assert_equal %i[overcharged duplicate], warnings(same_file)
    assert_equal [first], same_file.warnings.last.details[:twins]
    assert_equal [first], same_sum.warnings.sole.details[:twins]
    assert_empty warnings(in_order(total: 1_101))
  end

  test "one that was given back is no duplicate" do
    first = in_order
    first.refuse by: members(:anna), seen: first.version, reason: "Repetida"

    assert_empty warnings(in_order)
  end

  test "one that was reimbursed counts as a duplicate also when it was given back later" do
    first = in_order
    assert first.approve(by: members(:bernat), seen: first.version)
    owed = first.reimbursement
    assert owed.pay(seen: owed.mark, paid_by: members(:bernat), paid_on: Date.current, payment_method: "cash")
    first.reload.refuse by: members(:anna), seen: first.version, reason: "Repetida"

    assert_equal [:duplicate], warnings(in_order)
  end

  test "a warning stops nobody" do
    expense = in_order(file: nil)
    assert expense.approve(by: members(:anna), seen: expense.version)
  end

  test "a list asks the database as often for ten as for two" do
    two = Array.new(2) { in_order(total: 100 + it) }
    ten = two + Array.new(8) { in_order(total: 200 + it) }
    counts = [two, ten].map { |some| queries { Expense::Warnings.of(Expense.where(id: some).to_a) } }

    assert_equal counts.first, counts.last
  end

  private

  def in_order(file: receipt(100 + (@receipts = @receipts.to_i + 1), 40), **fields)
    fields = {note: "Per a la reunió", number: "R-1", **fields}
    expense = sent(file, **fields.slice(*filled.keys))
    assert expense.correct(by: members(:anna), seen: expense.version, **fields.except(*filled.keys)), expense.errors.full_messages.to_sentence
    expense
  end

  def warnings(expense) = Expense.find(expense.id).warnings.map(&:kind)
end
