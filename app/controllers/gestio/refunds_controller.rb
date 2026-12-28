class Gestio::RefundsController < Gestio::BaseController
  def index
    @requests = RefundRequest.waiting.includes(:payment, booking: {activity: :current_editions}).order(:created_at)
    @lists = Activity::RefundList.waiting
    refunds = Refund.all
    @refunds = one_page(refunds.includes(:decided_by, :reimbursement, payment: {payable: {activity: :current_editions}}).order(created_at: :desc, id: :desc), total: refunds.count)
    LessonPack.preload_contacts(@refunds.map { it.payment.payable })
  end
end
