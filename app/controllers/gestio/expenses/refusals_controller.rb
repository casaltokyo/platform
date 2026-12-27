class Gestio::Expenses::RefusalsController < Gestio::BaseController
  include OneExpense

  def create
    return show_form unless @expense.refuse(by: Current.member, seen:, reason: params.permit(:reason)[:reason].to_s)

    redirect_to gestio_expenses_path, status: :see_other, notice: t(".refused", name: @expense.submitted_by.name)
  end
end
