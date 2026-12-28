class Gestio::RefundRequestsController < Gestio::BaseController
  def update
    request = RefundRequest.find(params[:id])
    nothing_left = request.to_give.zero?
    answered = case params.expect(:decision)
    when "all" then request.grant_all(by: Current.member)
    when "part" then request.grant_part(params[:amount].to_i, by: Current.member, answer: params[:reason])
    when "nothing" then request.turn_down(by: Current.member, answer: params[:reason])
    end
    redirect_to gestio_refunds_path, status: :see_other, **(if answered
                                                              {notice: t((nothing_left && request.granted?) ? ".closed" : ".done")}
                                                            else
                                                              {alert: request.errors.full_messages.to_sentence}
                                                            end)
  end
end
