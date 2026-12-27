# Runs every minute and finds what a stopped process left behind.
class UnfinishedWorkJob < ApplicationJob
  def perform
    Rails.autoloaders.main.eager_load_dir Rails.root.join("app/models").to_s
    ApplicationRecord.descendants.select { it.include? Claimable }.each(&:carry_out_unfinished)
  end
end
