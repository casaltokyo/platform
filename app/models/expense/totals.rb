# The sums of the approved expenses among those of a year. The others wait, and are told apart, and so are
# those of outside entities: total is only what the Casal paid, and to_grant is what the grant gets of both. A
# receipt that is split over two activities is two expenses, each with its share.
class Expense::Totals
  Sum = Data.define(:name, :count, :total, :outside, :to_grant) do
    def spent = total + outside
  end

  attr_reader :approved, :waiting

  def initialize(expenses)
    @approved = expenses.approved.for_list.latest_first.to_a
    @sent = expenses.sent.includes(:activity).to_a
    @waiting = sum_of(nil, @sent)
  end

  def whole = @_whole ||= sum_of(nil, approved)
  def by_line = GrantLine::ALL.map { |line| sum_of(line, approved.select { it.grant_line == line }) }
  def by_activity = sums_by_activity(approved)
  def waiting_by_activity = sums_by_activity(@sent)

  private

  def sums_by_activity(expenses) = expenses.group_by(&:activity).map { |activity, those| sum_of(activity, those) }.sort_by { -it.spent }

  def sum_of(name, expenses)
    outside, ours = expenses.partition(&:outside?)
    Sum.new(name:, count: expenses.size, total: ours.sum(&:cost_to_activity), outside: outside.sum(&:cost_to_activity), to_grant: expenses.sum(&:cost_to_grant))
  end
end
