class Gestio::Reimbursements::PaymentsController < Gestio::BaseController
  before_action -> { @reimbursement = Reimbursement.find(params[:reimbursement_id]) }

  # It goes away when nothing in it is owed any more, also while somebody has its page open.
  rescue_from(ActiveRecord::RecordNotFound) { redirect_to gestio_reimbursements_path, status: :see_other, alert: t("gestio.reimbursements.payments.gone") }
  rescue_from(Reimbursement::Conflict) do
    @changed = true
    @reimbursement.assign_attributes payment
    show_again status: :conflict
  end

  def create
    seen = params.expect(:seen)
    if @reimbursement.pay(seen:, **payment.to_h.symbolize_keys)
      redirect_to gestio_reimbursements_path, status: :see_other, notice: t(".paid", amount: helpers.yens(@reimbursement.amount), name: @reimbursement.name)
    else
      # The money can be on its way already, so the next try is for the same things.
      @seen = seen if @reimbursement.pending?
      show_again
    end
  end

  def destroy
    if @reimbursement.undo_payment
      redirect_to gestio_reimbursements_path, status: :see_other, notice: t(".undone")
    else
      redirect_to gestio_reimbursement_path(@reimbursement), status: :see_other
    end
  end

  private

  def payment = params.expect(reimbursement: %i[paid_by_id paid_on payment_method])

  def show_again(status: :unprocessable_content) = render("gestio/reimbursements/show", status:)
end
