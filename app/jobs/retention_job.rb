class RetentionJob < ApplicationJob
  def perform
    WebhookEvent.forget_failed_content
    [AccessCode, PasskeyChallenge, Session].each(&:forget_old)
    EdgeRequest.forget_finished
  end
end
