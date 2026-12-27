# For the controllers of one conversation. Two members can have the same one open.
module OneConversation
  extend ActiveSupport::Concern

  included do
    before_action -> { @conversation = Conversation.find(params[:conversation_id]) }
    rescue_from(Conversation::Conflict) { show_again alert: t("gestio.conversations.conflict"), status: :conflict }
  end

  private

  def seen = params.expect(:seen)

  # With what was typed. The page has the new mark, so a second click counts.
  def show_again(alert: nil, **)
    flash.now[:alert] = alert
    @typed = params.dig(:message, :body)
    @conversation = Conversation.for_page.find(@conversation.id)
    render("gestio/conversations/show", **)
  end

  def back(notice) = redirect_to(gestio_conversation_path(@conversation), status: :see_other, notice:)
end
