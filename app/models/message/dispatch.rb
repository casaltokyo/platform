# The mail of an answer. When it cannot leave, the conversation waits for an answer again.
class Message::Dispatch < ApplicationRecord
  include Claimable

  belongs_to :message, inverse_of: :dispatch

  delegate :conversation, to: :message

  def give_back(error)
    transaction do
      super
      wait_again if failed?
    end
  end

  def came_back
    update! state: "failed"
    Incident.leave ApplicationGateway::Refused.because(:address_does_not_exist), key: incident_key, kind: incident_kind, record: self
    wait_again
  end

  # The conversation is answered from now, so that nobody else answers it while this one is on its way.
  def try_again
    transaction { super.tap { |restarted| conversation.answer_sent_again message if restarted } }
  end

  # Another answer takes its place, so nobody can send this one any more.
  def give_up = Incident.solve(key: incident_key)

  private

  def wait_again = (give_up unless conversation.answer_lost(message))

  def work = AnswerMailer.answer(message).deliver_now
end
