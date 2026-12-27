# For somebody of an outside entity, who sends its receipts with a personal link. It shows what was sent with
# this link and how it is, and nothing else of the Casal.
class Open::OutsideExpensesController < Open::BaseController
  FIELDS = %i[activity_choice description issued_on note supplier total]

  opened_by_personal_link OutsideEntity::LINK_TASK
  rate_limit to: 30, within: 1.minute, only: %i[create update], with: :too_many_tries
  before_action -> { @expense = @personal_link.expenses.find(params[:id]) }, only: %i[show update destroy]

  helper_method :activities

  def index
    @expense = @personal_link.expenses.new
    show_list
  end

  def create
    @expense = Expense.begin_with(receipt, personal_link: @personal_link)
    return send_off(seen: @expense.version) if @expense.persisted?

    @expense.assign_attributes typed
    show_list status: :unprocessable_content
  end

  def show
    back_to_list unless @expense.unsent?
  end

  def update
    arrival = Expense::Arrival.new(receipt) if receipt
    send_off seen: params.expect(:seen), receipt_arrival: arrival
  rescue Expense::Conflict
    @expense = @personal_link.expenses.find(@expense.id)
    return back_to_list(alert: changed) unless @expense.unsent?

    @expense.assign_attributes typed
    @expense.errors.add :base, changed
    show_again status: :conflict
  end

  def destroy
    deleted = @expense.delete_unsent(seen: params.expect(:seen))
    back_to_list(**(deleted ? {notice: t(".deleted")} : {alert: changed}))
  rescue Expense::Conflict
    back_to_list alert: changed
  end

  private

  def changed = t("open.outside_expenses.changed")

  def send_off(**)
    return show_again(status: :unprocessable_content) unless @expense.submit(**, **typed)

    back_to_list notice: t("open.outside_expenses.sent")
  end

  # A browser does not keep the file that was chosen. The one that began the expense is saved with it.
  def show_again(**)
    @expense.errors.add :receipt, Expense.refusal(:choose_again) if action_name == "update" && receipt && @expense.errors.exclude?(:receipt)
    render(:show, **)
  end

  def show_list(**)
    @expenses = @personal_link.expenses.where.not(id: @expense).includes(receipt_attachment: :blob).order(id: :desc)
    render(:index, **)
  end

  def back_to_list(**) = redirect_to(outside_expenses_path(secret: params[:secret]), status: :see_other, **)

  def receipt = params.require(:expense).permit(:receipt)[:receipt].presence

  def typed
    fields = params.expect(expense: FIELDS).to_h.symbolize_keys
    offered = activities.map(&:id)
    return fields if fields[:activity_choice].in? offered

    # The treasurer can have chosen one that is not for visitors, and the form could not show it.
    hidden_choice = @expense.activity_id && offered.exclude?(@expense.activity_id)
    hidden_choice ? fields.except(:activity_choice) : fields.merge(activity_choice: "")
  end

  # Those that every visitor can see.
  def activities
    @_activities ||= if Activity.on_site?
      Activity.dated.not_cancelled.shown_in(Edition::LANGUAGES).where(starts_at: 1.year.ago..3.months.from_now).includes(:live_editions).order(starts_at: :desc, id: :desc).to_a
    else
      []
    end
  end

  def too_many_tries = back_to_list(alert: t("open.too_many_tries"))
end
