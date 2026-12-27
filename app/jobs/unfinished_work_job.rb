class UnfinishedWorkJob < ApplicationJob
  def perform
    Rails.autoloaders.main.eager_load_dir Rails.root.join("app/models").to_s
    errors = ApplicationRecord.descendants.select { it.include? Claimable }.filter_map { error_in it }
    raise errors.first if errors.any?
  end

  private

  # The rows of one part must not stop those of the others.
  def error_in(model)
    model.give_up_abandoned
    model.carry_out_unfinished
    nil
  rescue => error
    error
  end
end
