require "test_helper"

class OtherIncomeTest < ActiveSupport::TestCase
  setup { @activity = activities(:chestnuts) }

  test "what a member types in is income of the activity, by the way that it came" do
    income amount: 180_000, way: "square"
    income amount: 20_000, way: "cash"
    income amount: 500, way: "cash", activity: activities(:secret)

    assert_equal [200_000, {"cash" => 20_000, "square" => 180_000}], Activity::Income.new(@activity).then { [it.total, it.by_way] }
  end

  test "it counts in the grant year of the activity, whatever day the money came" do
    @activity.update_columns starts_at: Time.zone.local(2027, 9, 30, 12), ends_at: Time.zone.local(2027, 9, 30, 20)
    travel_to Time.zone.local(2027, 10, 5)
    income received_on: Date.new(2027, 10, 4)
    assert_equal grant_years(:year_2026), Activity::Income.new(@activity).grant_year
  end

  test "an amount of nothing, a day to come, or a way that is not known is refused, and an activity with income stays" do
    refused = OtherIncome.new(activity: @activity, added_by: members(:anna), description: " ", amount: 0, way: "card", received_on: Date.tomorrow).tap(&:validate)
    assert_equal %i[amount description received_on way], refused.errors.attribute_names.sort

    income
    assert_not @activity.reload.destroy
  end

  private

  def income(activity: @activity, amount: 1000, way: "cash", received_on: Date.current, **)
    OtherIncome.create!(activity:, amount:, way:, received_on:, description: "Vendes de la parada", added_by: members(:anna), **)
  end
end
