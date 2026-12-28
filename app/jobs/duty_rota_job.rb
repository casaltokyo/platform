class DutyRotaJob < ApplicationJob
  def perform = DutyRota.continue
end
