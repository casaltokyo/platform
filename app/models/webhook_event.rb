# A message from an outside service, kept until it has been worked on. The service's own identifier
# stays, so a message that arrives again does nothing.
#
# StripeWebhook.process(event) does the work for the source "stripe". It only writes rows: it runs in
# one transaction with the end of the event, and a call to a service would hold the database.
class WebhookEvent < ApplicationRecord
  include Claimable

  KEPT_AFTER_FAILURE = 30.days

  scope :retryable, -> { failed.where.not(payload: nil) }

  def self.receive(source:, outside_id:, payload:)
    create_or_find_by!(source:, outside_id:) { it.payload = payload }
  end

  def self.forget_failed_content = failed.where(updated_at: ..KEPT_AFTER_FAILURE.ago).where.not(payload: nil).update_all(payload: nil)

  def data = JSON.parse(payload)
  def finish! = super(payload: nil)

  private

  def work = "#{source.camelize}Webhook".constantize.process(self)
  def work_and_finish = transaction { super }
end
