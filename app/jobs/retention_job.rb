class RetentionJob < ApplicationJob
  def perform = WebhookEvent.forget_failed_content
end
