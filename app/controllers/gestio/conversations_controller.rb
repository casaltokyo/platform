class Gestio::ConversationsController < Gestio::BaseController
  def index
    @on_duty = DutyTurn.member
    waiting = Conversation.waiting.for_list.partition { it.reading&.urgent? }.flatten
    @needless, waiting = waiting.partition { it.reading&.needs_answer? == false }
    @mine, others = waiting.partition { it.responsible == Current.member }
    @unassigned, others = others.partition { it.responsible.nil? }
    @late, @others = others.partition(&:late?)
    @settled = one_page(Conversation.settled.for_list, total: Conversation.settled.count)
  end

  def show
    @conversation = Conversation.for_page.find(params[:id])
    @draft = @conversation.reading&.draft unless params[:blank]
  end

  def destroy
    Conversation.find(params[:id]).destroy!
    redirect_to gestio_conversations_path, status: :see_other, notice: t(".deleted")
  end
end
