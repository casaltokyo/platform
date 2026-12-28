class Gestio::RefundRequestsController < Gestio::BaseController
  def update
    refund_request = RefundRequest.find(params[:id])
    nothing_left = refund_request.to_give.zero?
    answered = case params.expect(:decision)
    when "all" then refund_request.grant_all(by: Current.member)
    when "part" then refund_request.grant_part(params[:amount].to_i, by: Current.member, answer: params[:reason])
    when "nothing" then refund_request.turn_down(by: Current.member, answer: params[:reason])
    end
    return redirect_to(gestio_refunds_path, status: :see_other, alert: refund_request.errors.full_messages.to_sentence) unless answered

    redirect_to gestio_refunds_path, status: :see_other, notice: t((nothing_left && refund_request.granted?) ? ".closed" : ".done")
  end
end
