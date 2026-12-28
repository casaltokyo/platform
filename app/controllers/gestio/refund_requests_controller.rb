class Gestio::RefundRequestsController < Gestio::BaseController
  def update
    request = RefundRequest.find(params[:id])
    answered = case params.expect(:decision)
    when "all" then request.grant_all(by: Current.member)
    when "part" then request.grant_part(params[:amount].to_i, by: Current.member, answer: params[:reason])
    when "nothing" then request.turn_down(by: Current.member, answer: params[:reason])
    end
    redirect_to gestio_refunds_path, status: :see_other, **(answered ? {notice: t(".done")} : {alert: request.errors.full_messages.to_sentence})
  end
end
