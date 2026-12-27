module ConversationsHelper
  # Who settled it and how, without the answers that the page shows by themselves.
  def settlement_in_words(conversation)
    return if conversation.waiting? || conversation.messages.last.answer?

    t conversation.state, scope: "gestio.conversations.settled", name: conversation.settled_by.name, time: l(conversation.settled_at, format: :short)
  end
end
