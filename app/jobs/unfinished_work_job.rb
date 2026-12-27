class UnfinishedWorkJob < ApplicationJob
  def perform
    Rails.autoloaders.main.eager_load_dir Rails.root.join("app/models").to_s
    ApplicationRecord.descendants.select { it.include? Claimable }.each do |model|
      model.give_up_abandoned
      model.carry_out_unfinished
    end
  end
end
