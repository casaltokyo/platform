# One of the four lines, which is justified by itself.
class GrantReport::Line
  Concept = Data.define(:name, :count, :spent, :charged)

  attr_reader :expenses, :name

  def initialize(report, name, expenses, waiting)
    @report = report
    @name = name
    @expenses = expenses
    @waiting = waiting
  end

  def activities = @_activities ||= expenses.map(&:activity).uniq
  def rows = @_rows ||= GrantReport::PasteRows.new(expenses, grant_year:)
  def progress = @_progress ||= GrantReport::Progress.new(to_justify: grant_year.to_justify(name), granted: grant_year.granted(name), spent:)

  def spent = spent_in(expenses)
  def charged = charged_in(expenses)
  def spent_waiting = spent_in(@waiting)

  # Above what was granted, the treasurer has to charge less of some receipts.
  def charged_too_much = progress.granted && [charged - progress.granted, 0].max

  # As the settlement of the budget asks for them. The name is the one in the row, and a difference of an accent or a
  # capital makes no other concept.
  def concepts
    expenses.group_by { it.budget_line && BudgetLine.key_of(it.budget_line) }.values.map do |those|
      Concept.new(name: those.first.budget_line, count: those.size, spent: spent_in(those), charged: charged_in(those))
    end.sort_by { it.name.to_s }
  end

  def settlements
    income = @report.income_of(self)
    activities.map do |activity|
      brought = income[activity]
      GrantReport::Settlement.new(activity:, spent: spent_in(expenses.select { it.activity == activity }), participants: euros(brought&.of_participants.to_i), others: euros(brought&.of_the_rest.to_i),
        income_in: (@report.home_of_income(activity) unless brought))
    end
  end

  private

  delegate :euros, :grant_year, to: :@report, private: true

  def charged_in(expenses) = expenses.sum { euros it.cost_to_grant }
  def spent_in(expenses) = expenses.sum { euros it.cost_to_activity }
end
