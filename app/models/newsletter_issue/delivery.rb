# One issue for one person: the text that they get, and what happened with it.
class NewsletterIssue::Delivery < ApplicationRecord
  belongs_to :newsletter_issue
  belongs_to :batch, class_name: "NewsletterIssue::Batch"
  # Without one, the person was deleted from the contacts.
  belongs_to :contact, optional: true
  belongs_to :edition
  # For somebody who has not said a language.
  belongs_to :other_edition, class_name: "Edition", optional: true

  # Skipped are those whose mail was no longer wanted when it would leave: see wanted?.
  enum :state, %w[waiting sent refused skipped].index_by(&:itself), default: "waiting"

  # Nobody knows whether these arrived, and they are not sent again.
  scope :unclear, -> { waiting.where(batch: NewsletterIssue::Batch.failed.where.not(left_at: nil)) }

  def wanted? = contact.present? && newsletter_issue.readers.exists?(contact.id) && !twice?

  def mail
    NewsletterMailer.issue([edition, other_edition].compact, to: contact.email_address, secret: contact.identity.newsletter_secret).message.tap do
      it.metadata = {"batch" => batch_id, "delivery" => id}
    end
  end

  private

  # Two contacts that were joined meanwhile had one each.
  def twice? = newsletter_issue.deliveries.where(contact:).where.not(id:).where.not(state: "skipped").exists?(["state != 'waiting' OR id < ?", id])
end
