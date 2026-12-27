# For the controllers of one expense. Two people can have the same one open.
module OneExpense
  extend ActiveSupport::Concern

  # What the person who paid knows. The rest is for the treasurer.
  FIELDS = %i[activity_choice description issued_on note other_activity payment_method supplier total]
  TREASURER_FIELDS = %i[budget_line category charged_to_activity charged_to_grant charged_to_other_grant currency foreign_total grant_line grant_year_id left_out_because number official_type other_grant paid_on payment_proof several_receipts tax tax_id]

  included do
    before_action :find_expense
    rescue_from(Expense::Conflict) { show_conflict }
  end

  private

  def find_expense = @expense = Expense.find(params[:expense_id] || params[:id])

  def fields(names)
    typed = typed_fields(names)
    proof = typed.delete(:payment_proof)
    typed[:payment_proof_arrival] = Expense::Arrival.new(proof) if proof.present?
    typed
  end

  def typed_fields(names)
    typed = params.expect(expense: names).to_h.symbolize_keys
    # An activity that is not among the suggested ones comes from a list of its own.
    other = typed.delete(:other_activity)
    typed[:activity_choice] = other if typed[:activity_choice] == "other"
    typed
  end

  def seen = params.expect(:seen)

  def show_form(status: :unprocessable_content)
    # What was read and was not on the page yet. A field that was on it, and that somebody emptied, stays empty.
    seen_there = params[:expense].keys.map(&:to_sym) if params[:reading].present? && params[:reading] == @expense.reading_asked&.id
    @read = @expense.fill_in_from_reading(except: seen_there.to_a)
    ask_for_proof_again
    render "gestio/expenses/edit", status:
  end

  # A browser does not keep the file that was chosen.
  def ask_for_proof_again
    return if params.dig(:expense, :payment_proof).blank? || @expense.errors.include?(:payment_proof)

    @expense.errors.add :payment_proof, t("gestio.expenses.refusals.choose_again")
  end

  # What was typed stays on the screen, next to what the other person saved. A second save takes its place.
  def show_conflict
    @expense = Expense.find(@expense.id)
    @saved = @expense.dup
    @saved.activity = @expense.activity
    @expense.assign_attributes typed_fields(FIELDS + TREASURER_FIELDS).except(:payment_proof) if params.key?(:expense)
    @conflict = true
    @differences = helpers.differences(@expense, @saved)
    show_form status: :conflict
  end
end
