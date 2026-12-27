class PhotoProcessingJob < ApplicationJob
  # One picture at a time, because each one takes a good part of the memory.
  limits_concurrency key: "all", duration: Claimable::ABANDONED_AFTER

  def perform(photo) = photo.carry_out
end
