# Tells the board once of each conversation that is late, in the hours in which somebody can answer.
class LateConversationsJob < ApplicationJob
  def perform
    Conversation.late.find_each(&:remind) if Part.on?(:inbox) && WorkingTime.working_day?(Date.current)
  end
end
