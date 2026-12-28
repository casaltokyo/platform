module SampleConversations
  private

  def conversation(text = "Bon dia! Quan és la calçotada?", from: contacts(:merce), **)
    Conversation.begin_with(text, contact: from, email_address: from.email_address, name: from.name, language: "ca", **)
  end
end
