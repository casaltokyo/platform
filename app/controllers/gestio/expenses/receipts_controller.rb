class Gestio::Expenses::ReceiptsController < Gestio::BaseController
  include OneExpense

  def update
    arrival = Expense::Arrival.new(params.expect(:receipt))
    return show_form unless @expense.replace_receipt(arrival, by: Current.member, seen:)

    redirect_to edit_gestio_expense_path(@expense), status: :see_other, notice: t(".replaced")
  end
end
