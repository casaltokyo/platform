# A mail that arrived at info@. While the part is off the board reads it in its own mail, and nothing is kept.
module PostmarkInboundWebhook
  def self.process(event)
    Conversation.take_in InboundMail.new(event.data) if Part.on?(:inbox)
  end
end
