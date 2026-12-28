class Gestio::Conversations::AnswersController < Gestio::BaseController
  include OneConversation

  def create
    return back(t(".sent")) if @conversation.answer(params.expect(message: [:body])[:body], by: Current.member, seen:)

    show_again alert: t(".not_sent", most: Message::LONGEST_ANSWER), status: :unprocessable_content
  end
end
