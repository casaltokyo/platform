module ConversationsHelper
  # Who settled it and how, without the answers that the page shows by themselves.
  def settlement_in_words(conversation)
    return if conversation.waiting? || conversation.settled_by_answer?

    # Whoever closed it in the site before this one is not known.
    return t("gestio.conversations.settled.old_site") unless conversation.settled_by

    t conversation.state, scope: "gestio.conversations.settled", name: conversation.settled_by.name, time: l(conversation.settled_at, format: :short)
  end
end
