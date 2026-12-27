class UnfinishedWorkJob < ApplicationJob
  def perform
    first, *others = models.product(%i[give_up_abandoned carry_out_unfinished]).filter_map { |model, step| error_in model, step }

    others.each { Rails.error.report it, handled: true }
    raise first if first
  end

  private

  def models
    Rails.autoloaders.main.eager_load_dir Rails.root.join("app/models").to_s
    ApplicationRecord.descendants.select { it.include? Claimable }
  end

  # The rows of one part must not stop those of the others.
  def error_in(model, step)
    model.public_send step
    nil
  rescue => error
    error
  end
end
