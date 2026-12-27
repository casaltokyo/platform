require "test_helper"
require "support/sample_expenses"

class OutsideEntityTest < ActiveSupport::TestCase
  include SampleExpenses

  setup { @entity = outside_entities(:friends) }

  test "a receipt of another entity keeps its line of the grant, and the Casal neither paid it nor owes it" do
    expense = sent_from_outside
    assert_equal [nil, @entity, "Dolors (Grup de prova)", nil], [expense.submitted_by, expense.outside_entity, expense.sender, expense.payment_method]
    assert expense.approve(by: members(:bernat), seen: expense.version, activity_choice: "running", grant_line: "L2")

    assert_equal ["approved", "L2", nil, 0], [expense.reload.state, expense.grant_line, expense.payment_method, expense.owed]
    assert_empty Reimbursement.pending
    assert_includes grant_years(:year_2026).expenses, expense
    assert_not_includes CasalYear.new(year: 2026).expenses, expense
  end

  test "nobody can say that the Casal, or somebody of it, paid it" do
    Expense::PAYMENT_METHODS.each do |payment_method|
      expense = sent_from_outside
      assert_not expense.correct(by: members(:bernat), seen: expense.version, payment_method:)
      assert_equal ["La va pagar una altra entitat, i no el Casal."], expense.errors[:payment_method]
    end
  end

  test "it arrives without an activity, and is approved only with one" do
    expense = sent_from_outside
    assert_nil expense.activity

    assert_not expense.approve(by: members(:bernat), seen: expense.version)
    assert_equal({activity_choice: ["Tria una activitat."]}, expense.errors.to_hash)
  end

  test "it needs its receipt, a link and somebody who sent it" do
    assert_equal [:receipt], Expense.begin_with(nil, personal_link: outside_link).errors.attribute_names
    assert_equal [:personal_link], Expense.new(outside_entity: @entity).tap { it.receipt_arrival = Expense::Arrival.new(receipt(60, 40)) }.tap(&:validate).errors.attribute_names
    assert_equal [:submitted_by], Expense.new.tap(&:validate).errors.attribute_names
  end

  test "an entity that has sent receipts is not deleted, and another goes with its links" do
    outside_link
    sent_from_outside
    assert_not @entity.destroy

    other = OutsideEntity.create!(name: " Un  altre grup ")
    assert_equal "Un altre grup", other.name
    link = outside_link(entity: other)
    assert other.destroy
    assert_not PersonalLink.exists?(link.id)
  end

  test "a link lasts until the grant of the year that runs has been justified" do
    {"2026-12-01" => "2027-12-31", "2027-09-30" => "2027-12-31", "2027-10-01" => "2028-12-31"}.each do |day, last|
      travel_to Time.zone.parse("#{day} 12:00") do
        assert_equal Date.parse(last), OutsideEntity.links_end_at.to_date, day
      end
    end
  end
end
