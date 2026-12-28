class Gestio::RefundsController < Gestio::BaseController
  def index
    @requests = RefundRequest.waiting.includes(payment: :refunds, booking: [:attendees, :products, activity: :current_editions]).order(:created_at)
    @lists = Activity::RefundList.waiting
    @refunds = one_page(Refund.includes(:decided_by, payment: {payable: {activity: :current_editions}}).order(created_at: :desc, id: :desc), total: Refund.count)
    LessonPack.preload_contacts(@refunds.map { it.payment.payable })
  end
end
