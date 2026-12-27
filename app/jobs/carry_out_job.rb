class CarryOutJob < ApplicationJob
  def perform(row) = row.carry_out
end
