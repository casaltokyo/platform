# What a member answers from the workspace, in the language in which the person wrote.
class AnswerMailer < ApplicationMailer
  self.part = :inbox

  def answer(message)
    @message = message
    @conversation = message.conversation
    @before = @conversation.shared_messages.received.where(id: ...message.id).last

    I18n.with_locale(@conversation.language || I18n.default_locale) do
      mail to: @conversation.email_address, subject: ("Re: #{@conversation.subject}" if @conversation.subject), message_id: in_brackets(message.mail_id), **thread_of(message)
    end
    # Postmark gives it back when the mail does not arrive.
    self.message.metadata = {"answer" => message.id}
  end

  private

  # So that the mail program of the person shows it below what they wrote.
  def thread_of(message)
    before = @conversation.shared_messages.where(id: ...message.id).filter_map(&:mail_id).last(InboundMail::MOST_REFERENCES)
    return {} if before.empty?

    {in_reply_to: in_brackets(before.last), references: before.map { in_brackets it }.join(" ")}
  end

  def in_brackets(mail_id) = "<#{mail_id}>"
end
