# What one call to the AI used and cost, in dollars. It holds nothing of what was asked or answered, so
# it stays when the proposal goes.
class AssistantCall < ApplicationRecord
  def self.count_in(task, usage) = create!(purpose: task.class.purpose, kind: task.kind, **usage.to_h)

  scope :this_month, -> { where(created_at: Time.current.all_month) }
end
