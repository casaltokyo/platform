# One issue for one person: the text that they get, and what happened with it.
class NewsletterIssue::Delivery < ApplicationRecord
  belongs_to :newsletter_issue
  belongs_to :batch, class_name: "NewsletterIssue::Batch"
  # Without one, the person was deleted from the contacts.
  belongs_to :contact, optional: true
  belongs_to :edition
  # For somebody who has not said a language.
  belongs_to :other_edition, class_name: "Edition", optional: true

  include Mailing::Delivery

  scope :with_recipients, -> { includes(contact: :identity) }

  alias_method :recipient, :contact

  # One address that mail does not reach would stop the whole batch.
  def wanted?
    contact&.identity.present? && contact.subjects.include?(batch.subject) && PostmarkGateway.reaches?(contact.email_address) && !twice?
  end

  private

  def written = NewsletterMailer.issue([edition, other_edition].compact, to: contact.email_address, secret: contact.identity.newsletter_secret, subject: batch.subject)

  # Two contacts that were joined meanwhile had one each.
  def twice? = newsletter_issue.deliveries.where(contact:).where.not(id:).where.not(state: "skipped").exists?(["state != 'waiting' OR id < ?", id])
end
