class EdgePurgeJob < ApplicationJob
  def perform
    EdgePurge.send_due
    self.class.set(wait_until: EdgeRequest.next_turn).perform_later if EdgePurge.due.exists?
  end
end
