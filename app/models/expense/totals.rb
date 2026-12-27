# The sums of the approved expenses among those of a year. The others wait, and are told apart. A receipt that
# is split over two activities is two expenses, each with its share.
class Expense::Totals
  Sum = Data.define(:name, :count, :total, :to_grant)

  attr_reader :approved, :waiting

  def initialize(expenses)
    @approved = expenses.approved.for_list.latest_first.to_a
    @waiting = sum_of(nil, expenses.sent.to_a)
  end

  def whole = sum_of(nil, approved)
  def by_line = GrantLine::ALL.map { |line| sum_of(line, approved.select { it.grant_line == line }) }
  def by_activity = approved.group_by(&:activity).map { |activity, expenses| sum_of(activity, expenses) }.sort_by { -it.total }

  private

  def sum_of(name, expenses) = Sum.new(name:, count: expenses.size, total: expenses.sum(&:cost_to_activity), to_grant: expenses.sum(&:cost_to_grant))
end
