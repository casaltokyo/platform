class Gestio::Conversations::AnswersController < Gestio::BaseController
  include OneConversation

  def create
    text = params.expect(message: [:body])[:body]
    # Of the draft that was in the form, also when a newer message has its own by now.
    draft = Proposal.done.find_by(id: params[:reading], record: @conversation.messages.to_a)
    gap = Message::Reading.new(draft).gap_in(text) if draft
    return show_again(alert: t(".gap", gap:), status: :unprocessable_content) if gap
    return back(t(".sent")) if @conversation.answer(text, by: Current.member, seen:, reading: params[:reading])

    show_again alert: t(".not_sent", most: Message::LONGEST_ANSWER), status: :unprocessable_content
  end
end
