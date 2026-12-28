class PhotoCopyJob < ApplicationJob
  # One copy at a time, because each one holds a whole picture in memory.
  limits_concurrency key: "all", duration: Claimable::ABANDONED_AFTER

  def perform(upload) = upload.carry_out
end
