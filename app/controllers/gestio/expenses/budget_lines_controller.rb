# From the budget of its activity.
class Gestio::Expenses::BudgetLinesController < Gestio::BaseController
  include OneExpense

  def update
    if @expense.correct(by: Current.member, seen:, budget_line: params.expect(:budget_line))
      redirect_to gestio_activity_budget_path(@expense.activity), status: :see_other, notice: t(".placed", name: @expense.budget_line)
    else
      show_form
    end
  end
end
