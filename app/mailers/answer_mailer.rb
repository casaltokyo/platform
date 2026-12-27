# What a member answers from the workspace, in the language in which the person wrote.
class AnswerMailer < ApplicationMailer
  self.part = :inbox

  def answer(message)
    @message = message
    @conversation = message.conversation
    @before = @conversation.messages.received.where(id: ...message.id).last

    I18n.with_locale(@conversation.language || I18n.default_locale) do
      mail to: @conversation.email_address, message_id: "<#{message.mail_id}>"
    end
  end
end
