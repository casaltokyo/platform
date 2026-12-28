class RecapRequestsJob < ApplicationJob
  def perform = Recap.ask_for_missing
end
