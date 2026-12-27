require "test_helper"

class ChildTest < ActiveSupport::TestCase
  test "without an answer about photos it is no" do
    pau, laia = children(:pau, :laia)

    assert_equal [true, false], [pau.photos_allowed?, laia.photos_allowed?]
    laia.update! photos_allowed: false
    assert_not_nil laia.photos_answered_at
    laia.update! photos_allowed: nil
    assert_nil laia.photos_answered_at
  end

  test "the age counts from the birthday" do
    pau = children(:pau)

    assert_equal [5, 6], [Date.new(2027, 2, 27), Date.new(2027, 2, 28)].map { pau.age on: it }
    assert_equal [2, 3, 4], [Date.new(2027, 2, 27), Date.new(2027, 2, 28), Date.new(2028, 2, 29)].map { Child.new(birth_date: "2024-02-29").age on: it }
    assert_nil Child.new.age
  end

  test "a name, a birth date and the allergies are encrypted in the database" do
    row = Child.connection.select_one("SELECT * FROM children WHERE id = '#{children(:pau).id}'")

    assert_equal ["Pau Inventat", Date.new(2021, 2, 28), "Cacauets"], children(:pau).then { [it.name, it.birth_date, it.allergies] }
    row.values_at("name", "birth_date", "allergies").each { assert_match(/\A{"p":/, it) }
  end

  test "a birth date in the future or a name that is missing is refused" do
    child = families(:patufet).children.new(birth_date: 1.day.from_now)

    assert_not child.valid?
    assert_equal %i[birth_date name], child.errors.attribute_names.sort
  end
end
