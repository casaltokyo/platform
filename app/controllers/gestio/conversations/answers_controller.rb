class Gestio::Conversations::AnswersController < Gestio::BaseController
  include OneConversation

  def create
    text = params.expect(message: [:body])[:body]
    gap = @conversation.reading&.gap_in(text) if params[:reading]
    return show_again(alert: t(".gap", gap:), status: :unprocessable_content) if gap
    return back(t(".sent")) if @conversation.answer(text, by: Current.member, seen:, reading: params[:reading])

    show_again alert: t(".not_sent", most: Message::LONGEST_ANSWER), status: :unprocessable_content
  end
end
