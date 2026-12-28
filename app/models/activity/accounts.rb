# What an activity has brought in, what it has cost and what is left. It is the money of the Casal: a receipt of an
# outside entity is told apart, and is in no sum.
class Activity::Accounts
  attr_reader :activity, :income

  class << self
    def of(activities)
      income = Activity::Income.of(activities)
      totals = Expense::Totals.new(Expense.where(activity: activities))
      spent = totals.by_activity.index_by(&:name)
      waiting = totals.waiting_by_activity.index_by(&:name)
      activities.map { new(it, income: income.fetch(it), spent: spent[it], waiting: waiting[it]) }
    end

    # Those of a grant year in which money has moved. An expense is with its activity, also when the treasurer charges
    # it to the grant of another year.
    def in_year(grant_year) = of(grant_year.activities).select(&:any?)
  end

  def initialize(activity, income:, spent:, waiting:)
    @activity = activity
    @income = income
    @spent = spent
    @waiting = waiting
  end

  def spent = @spent&.total.to_i
  def fees = income.fees
  def cost = spent + fees
  def balance = income.total - cost

  # What was sent and nobody has approved yet.
  def waiting = @waiting&.total.to_i
  def paid_by_others = @spent&.outside.to_i

  def any? = [income.total, cost, waiting, paid_by_others].any?(&:positive?)
end
