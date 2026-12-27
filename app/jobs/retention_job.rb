# Deletes every day what may no longer be kept.
class RetentionJob < ApplicationJob
  def perform = WebhookEvent.forget_failed_content
end
