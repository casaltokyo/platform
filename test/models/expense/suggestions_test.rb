require "test_helper"
require "support/sample_expenses"

class Expense::SuggestionsTest < ActiveSupport::TestCase
  include SampleExpenses

  setup do
    @near = activity_on(Date.new(2026, 11, 22), "Passejada")
    @next = activity_on(Date.new(2026, 11, 15), "Sopar")
    @far = activity_on(Date.new(2026, 12, 20), "Taller de panellets")
  end

  test "the two nearest in date" do
    assert_equal [@near, @next], suggested
  end

  test "one whose name says what was bought goes first" do
    assert_equal [@far, @near], suggested(bought: "Motlles de panellet")
  end

  test "none that was cancelled, has no page or is months away" do
    @near.update! cancelled_at: Time.current
    @next.update! kind_name: "internal"

    assert_equal [@far], suggested
    assert_empty suggested(day: Date.new(2027, 6, 1))
  end

  private

  def suggested(day: Date.new(2026, 11, 20), bought: nil) = Expense::Suggestions.new(day:, bought:).activities
end
