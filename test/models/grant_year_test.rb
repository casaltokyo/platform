require "test_helper"

class GrantYearTest < ActiveSupport::TestCase
  test "creating the same year twice leaves one, with its two activities" do
    first, second = Array.new(2) { GrantYear.beginning_in(2027) }

    assert_equal first, second
    assert_equal 1, GrantYear.where(starts_on: "2027-10-01").count
    assert_equal ["Funcionament", "Classes d'adults"], first.reload.standing_activities.map(&:name)
    assert_equal [Date.new(2027, 10, 1), Date.new(2028, 9, 30), "2027-28"], [first.starts_on, first.ends_on, first.name]
  end

  test "a standing activity has no date, no page and no sign-up" do
    standing = activities(:running)

    assert_equal [false, false, false, nil, []], [standing.dated?, standing.visible?, standing.takes_sign_ups?, standing.path, standing.next_phases]
    assert_not_includes Activity.dated, standing
    assert_not Activity.new(kind_name: "standing").valid?
  end

  test "a day belongs to one grant year" do
    after = GrantYear.beginning_in(2027)

    {"2026-09-30" => nil, "2026-10-01" => grant_years(:year_2026), "2027-09-30" => grant_years(:year_2026), "2027-10-01" => after}.each do |day, year|
      assert_equal [year], [GrantYear.of(Date.iso8601(day))], day
    end
  end

  test "the next one to create follows the last, or is that of today" do
    assert_equal 2027, GrantYear.next_to_create

    Expense.delete_all
    Activity.where(kind_name: "standing").delete_all
    GrantYear.delete_all
    {"2027-09-30" => 2026, "2027-10-01" => 2027}.each do |day, year|
      travel_to Time.zone.parse("#{day} 12:00")
      assert_equal year, GrantYear.next_to_create
    end
  end
end
