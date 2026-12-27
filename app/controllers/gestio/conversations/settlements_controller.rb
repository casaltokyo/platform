class Gestio::Conversations::SettlementsController < Gestio::BaseController
  include OneConversation

  WAYS = %w[answered no_answer]

  def create
    return head(:unprocessable_content) unless params[:as].in? WAYS

    @conversation.settle params[:as], by: Current.member, seen: seen
    redirect_to gestio_conversations_path, status: :see_other, notice: t(".done")
  end

  def destroy
    @conversation.reopen
    back t(".reopened")
  end
end
