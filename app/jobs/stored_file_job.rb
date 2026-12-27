class StoredFileJob < ApplicationJob
  # One copy at a time, because an album has hundreds and the mail needs a worker meanwhile. A removal
  # does not wait for the copies.
  limits_concurrency key: ->(file) { file.operation }, duration: Claimable::ABANDONED_AFTER

  def perform(file) = file.carry_out
end
