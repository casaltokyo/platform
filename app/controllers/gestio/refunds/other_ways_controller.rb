class Gestio::Refunds::OtherWaysController < Gestio::BaseController
  def create
    outcome = Refund.find(params[:refund_id]).pay_another_way(by: Current.member) ? {notice: t(".done")} : {alert: t(".not_now")}
    redirect_to gestio_refunds_path, status: :see_other, **outcome
  end
end
