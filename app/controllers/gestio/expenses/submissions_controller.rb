class Gestio::Expenses::SubmissionsController < Gestio::BaseController
  include OneExpense

  def update
    return show_form unless @expense.submit(seen:, **fields(FIELDS))

    redirect_to gestio_expenses_path, status: :see_other, notice: t(".sent", amount: helpers.yens(@expense.total))
  end
end
