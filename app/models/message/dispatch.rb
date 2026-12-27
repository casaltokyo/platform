# The mail of an answer. When it cannot leave, the conversation waits for an answer again.
class Message::Dispatch < ApplicationRecord
  include Claimable

  belongs_to :message, inverse_of: :dispatch

  delegate :conversation, to: :message

  def finish!(**)
    transaction do
      super
      conversation.answer_left message
    end
  end

  def give_back(error)
    transaction do
      super
      conversation.answer_lost message if failed?
    end
  end

  private

  def work = AnswerMailer.answer(message).deliver_now
end
