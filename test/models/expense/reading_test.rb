require "test_helper"
require "support/sample_expenses"

class Expense::ReadingTest < ActiveSupport::TestCase
  include SampleExpenses

  test "the photo of a till receipt fills the form, and nothing is saved until somebody confirms it" do
    expense = read_by_assistant { draft(receipt(60, 40)) }
    assert_equal [nil, nil], expense.values_at(:supplier, :total)

    filled = expense.fill_in_from_reading
    assert_equal ["Botiga de prova", "T1234567890123", Date.new(2026, 10, 2), 1_100, 100, "Gots i plats de paper"],
      expense.values_at(:supplier, :tax_id, :issued_on, :total, :tax, :description)
    assert_includes filled, :tax_id
    assert_nil Expense.find(expense.id).supplier
    assert_equal ["draft", nil], [expense.state, expense.reading_asked.decision]
  end

  test "what somebody has typed stays" do
    expense = read_by_assistant { draft(receipt(60, 40)) }
    expense.supplier = "Forn de prova"

    assert_not_includes expense.fill_in_from_reading, :supplier
    assert_equal "Forn de prova", expense.supplier
  end

  test "the currency that somebody saved stays, and takes only an amount of its own" do
    Fake::OpenRouterGateway.answers["receipt_reading"] = answer(currency: "USD", total: 12.5)
    {["JPY", nil] => ["USD", 12.5], ["USD", nil] => ["USD", 12.5], ["EUR", nil] => ["EUR", nil], ["EUR", 9] => ["EUR", 9], ["JPY", 9] => ["JPY", 9]}.each do |saved, shown|
      expense = read_by_assistant { draft(receipt(60, 40)) }
      expense.update! currency: saved.first, foreign_total: saved.last
      expense.fill_in_from_reading

      assert_equal shown, expense.values_at(:currency, :foreign_total), saved.inspect
    end
  end

  test "whoever approves confirms the reading that was on the screen" do
    expense = read_by_assistant { draft(receipt(60, 40)) }
    expense.submit(seen: expense.version, **filled)
    assert_nil expense.reading_asked.reload.decision

    assert expense.approve(by: members(:bernat), seen: expense.version, reading: expense.reading_asked.id, number: "R-0042")
    assert_equal ["accepted", members(:bernat)], [expense.reading_asked.reload.decision, expense.reading_asked.decided_by]
  end

  test "nothing is read without the key" do
    on_the_server { draft(receipt(60, 40)) }
    assert_empty Proposal.all
  end

  test "what the assistant could not read leaves nothing to do once somebody has typed it" do
    Fake::OpenRouterGateway.fail_with ApplicationGateway::Refused.new("No")
    expense = read_by_assistant { draft(receipt(60, 40)) }
    assert_predicate expense.reading_asked, :failed?
    assert_equal 1, Incident.unsolved.where(record: expense.reading_asked).count

    assert expense.submit(seen: expense.version, **filled)
    assert_empty Incident.unsolved.where(record: expense.reading_asked)
  end

  test "another photo is read again, and the answer about the first is gone" do
    expense = read_by_assistant { draft(receipt(60, 40)) }
    Fake::OpenRouterGateway.answers["receipt_reading"] = answer(supplier: "Forn de prova")
    read_by_assistant { expense.tap { it.replace_receipt(Expense::Arrival.new(receipt(50, 40)), by: members(:anna), seen: it.version) } }

    assert_equal "Forn de prova", Expense.find(expense.id).reading.fields[:supplier]
    assert_equal %w[discarded], expense.proposals.where.not(decision: nil).pluck(:decision)
  end

  test "another photo from outside is read again" do
    expense = read_by_assistant { sent_from_outside }
    expense.refuse by: members(:anna), seen: expense.version, reason: "No es llegeix"
    Fake::OpenRouterGateway.answers["receipt_reading"] = answer(supplier: "Forn de prova")
    read_by_assistant { expense.tap { assert it.submit(seen: it.version, receipt_arrival: Expense::Arrival.new(receipt(50, 40))) } }

    assert_equal "Forn de prova", Expense.find(expense.id).reading.fields[:supplier]
    assert_equal %w[discarded], expense.proposals.where.not(decision: nil).pluck(:decision)
  end

  test "what was read in the first photo is not taken for the second, which nobody reads" do
    expense = read_by_assistant { draft(receipt(60, 40)) }
    expense.submit(seen: expense.version, **filled)
    assert expense.approve(by: members(:bernat), seen: expense.version, reading: expense.reading_asked.id)
    assert_equal 1_100, Expense.find(expense.id).reading.total

    on_the_server { assert expense.replace_receipt(Expense::Arrival.new(receipt(50, 40)), by: members(:anna), seen: expense.version) }
    assert_nil Expense.find(expense.id).reading
  end

  test "an answer in another currency leaves the yen for a person" do
    fields = Expense::Reading.new(answer(currency: "eur", total: 12.5, tax: 2.5)).fields

    assert_equal ["EUR", 12.5], fields.values_at(:currency, :foreign_total)
    assert_not_operator fields, :key?, :total
    assert_not_operator fields, :key?, :tax
  end

  test "an answer that makes no sense fills nothing" do
    fields = Expense::Reading.new(answer(date: "2026-13-45", total: -5, tax: nil, supplier: " ", bought: "a" * 300)).fields

    assert_equal %i[category description number tax_id], fields.keys.sort
    assert_equal 255, fields[:description].length
  end

  test "several receipts in one photo" do
    fields = Expense::Reading.new(answer.transform_values { nil }.merge("several_receipts" => true)).fields
    assert_equal({several_receipts: true}, fields)
  end
end
