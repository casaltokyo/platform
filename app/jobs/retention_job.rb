class RetentionJob < ApplicationJob
  def perform
    WebhookEvent.forget_failed_content
    [AccessCode, Attendee, ContactMessage, Conversation, Donation, PasskeyChallenge, PhotoSender, Session, SubscriptionRequest].each(&:forget_old)
    EdgeRequest.forget_finished
    ManualSource.forget_abandoned
    # What a deletion left behind when its job was lost.
    ActiveStorage::Blob.unattached.where(created_at: ..1.day.ago).find_each(&:purge)
  end
end
