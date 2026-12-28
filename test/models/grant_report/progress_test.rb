require "test_helper"

class GrantReport::ProgressTest < ActiveSupport::TestCase
  test "a line at 48% is lost, and says how much is missing to reach 60% and 80%" do
    progress = progress(spent: "480", to_justify: "1000", granted: "400")

    assert_equal [:lost, 0], [progress.state, progress.kept]
    assert_equal [120, 320], GrantReport::Progress::LIMITS.map { progress.missing_to it }
  end

  test "between 60% and 80% the grant is cut in proportion, and from 80% on it stays whole" do
    assert_equal [:cut, BigDecimal(240)], state(spent: "600", to_justify: "1000", granted: "400")
    assert_equal [:cut, BigDecimal("319.99")], state(spent: "799.98", to_justify: "1000", granted: "400")
    assert_equal [:whole, BigDecimal(400)], state(spent: "800", to_justify: "1000", granted: "400")
    assert_equal [:whole, BigDecimal(400)], state(spent: "1500", to_justify: "1000", granted: "400")
    assert_equal [:lost, 0], state(spent: "599.99", to_justify: "1000", granted: "400")
  end

  test "spending what is missing is enough, also when the limit has parts of a cent" do
    progress = progress(spent: "100", to_justify: "333.33", granted: "200")

    assert_equal [BigDecimal(100), BigDecimal("166.67")], GrantReport::Progress::LIMITS.map { progress.missing_to it }
    assert_equal :cut, progress.with(spent: progress.spent + 100).state
    assert_equal :whole, progress.with(spent: progress.spent + BigDecimal("166.67")).state
    assert_equal 0, progress.with(spent: BigDecimal(300)).missing_to(GrantReport::Progress::WHOLE_FROM)
  end

  test "until a member types the amounts nobody knows" do
    assert_equal [:unknown, nil], state(spent: "10", to_justify: nil, granted: "5")
    assert_equal [:lost, nil], state(spent: "10", to_justify: "100", granted: nil)
  end

  private

  def progress(**amounts) = GrantReport::Progress.new(**amounts.transform_values { it && BigDecimal(it) })
  def state(**) = progress(**).then { [it.state, it.kept] }
end
