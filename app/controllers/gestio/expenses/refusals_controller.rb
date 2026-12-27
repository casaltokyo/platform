class Gestio::Expenses::RefusalsController < Gestio::BaseController
  include OneExpense

  def create
    return show_form unless @expense.refuse(by: Current.member, seen:, reason: params.expect(:reason))

    redirect_to gestio_expenses_path, status: :see_other, notice: t(".refused", name: @expense.submitted_by.name)
  end
end
