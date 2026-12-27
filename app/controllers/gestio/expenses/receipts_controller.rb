# With Turbo only the receipt and what depends on it change on the page, and what was typed stays.
class Gestio::Expenses::ReceiptsController < Gestio::BaseController
  include OneExpense

  rescue_from Expense::Conflict do
    respond_to do |format|
      format.html { show_conflict }
      format.turbo_stream { render "gestio/expenses/receipts/changed_meanwhile", status: :conflict }
    end
  end

  def update
    replaced = @expense.replace_receipt(Expense::Arrival.new(params.expect(:receipt)), by: Current.member, seen:)

    respond_to do |format|
      format.html { replaced ? redirect_to(edit_gestio_expense_path(@expense), status: :see_other, notice: t(".replaced")) : show_form }
      format.turbo_stream { render replaced ? :update : :refused, status: replaced ? :ok : :unprocessable_content }
    end
  end
end
