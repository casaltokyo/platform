# Saves what is on the screen and approves it, in one step.
class Gestio::Expenses::ApprovalsController < Gestio::BaseController
  include OneExpense

  def update
    return show_form unless @expense.approve(by: Current.member, seen:, reading: params[:reading], **fields(FIELDS + TREASURER_FIELDS))

    redirect_to gestio_expenses_path, status: :see_other, notice: t(".approved", amount: helpers.yens(@expense.total))
  end
end
