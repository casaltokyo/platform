class Gestio::ReimbursementsController < Gestio::BaseController
  def index
    @pending = Reimbursement.pending.for_list.sort_by { [Contact.fold(it.name), it.id] }
    @paid = one_page(Reimbursement.last_paid_first.includes(:paid_by, *Reimbursement::OWED), total: Reimbursement.paid.count)
  end

  def show
    @reimbursement = Reimbursement.includes(expenses: {activity: :current_editions}, refunds: :payment).find(params[:id])
    Payable.load_for @reimbursement.refunds.filter_map(&:payment)
  end
end
