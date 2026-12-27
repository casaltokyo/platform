class Gestio::ExpensesController < Gestio::BaseController
  include OneExpense

  skip_before_action :find_expense, only: %i[index create]

  def index
    show_list
  end

  # Without a file, for what has no receipt.
  def create
    @expense = Expense.begin_with(params[:receipt].presence, by: Current.member)
    return show_list(status: :unprocessable_content) unless @expense.persisted?

    redirect_to edit_gestio_expense_path(@expense), status: :see_other
  end

  def edit
    @read = @expense.fill_in_from_reading
  end

  def update
    was_approved = @expense.approved?
    if @expense.correct(by: Current.member, seen:, reading: params[:reading], **fields(FIELDS + TREASURER_FIELDS))
      redirect_to edit_gestio_expense_path(@expense), status: :see_other, notice: t((was_approved && @expense.sent?) ? ".to_approve_again" : ".saved")
    else
      show_form
    end
  end

  def destroy
    return redirect_to(edit_gestio_expense_path(@expense), status: :see_other, alert: t(".sent")) unless @expense.can_be_deleted?

    @expense.destroy!
    redirect_to gestio_expenses_path, status: :see_other, notice: t(".deleted")
  end

  private

  def show_list(**)
    expenses = Expense.for_list.latest_first
    @unfinished = expenses.where(state: %w[draft refused])
    @to_approve = expenses.sent
    render(:index, **)
  end
end
