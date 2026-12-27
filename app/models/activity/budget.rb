# What an activity was expected to cost next to what was spent. An approved expense counts in the line of its
# name, and in none when it has no name. Those of outside entities are not money of the Casal.
class Activity::Budget
  Row = Data.define(:name, :line, :expenses) do
    def planned = line&.planned
    def spent = expenses.sum(&:cost_to_activity)
    def over? = !planned.nil? && spent > planned
  end

  attr_reader :rows, :unplaced, :waiting

  def initialize(activity)
    expenses = activity.expenses.of_the_casal.latest_first.to_a
    approved = expenses.select(&:approved?)
    @waiting = expenses.select(&:sent?)
    @unplaced = approved.reject(&:budget_line)
    @rows = rows_of(activity.budget_lines, approved.select(&:budget_line).group_by { BudgetLine.key_of(it.budget_line) })
  end

  def planned = rows.sum { it.planned.to_i }
  def spent = rows.sum(&:spent) + spent_unplaced
  def spent_unplaced = unplaced.sum(&:cost_to_activity)

  # What was sent and nobody has approved yet.
  def amount_waiting = waiting.sum(&:cost_to_activity)

  def to_place = unplaced + waiting.reject(&:budget_line)

  def unpriced? = rows.any? { it.line && it.planned.nil? }

  # To choose the line of an expense.
  def names = rows.map(&:name)

  private

  def rows_of(lines, spent)
    planned = lines.map { Row.new(name: it.name, line: it, expenses: spent.delete(BudgetLine.key_of(it.name)).to_a) }
    planned + spent.values.map { Row.new(name: it.first.budget_line, line: nil, expenses: it) }.sort_by(&:name)
  end
end
