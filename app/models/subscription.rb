# That a person receives one subject of the newsletter, from when they said so until they left. Whoever
# comes back gets a new row, so each one keeps where it came from and the text that was read then.
class Subscription < ApplicationRecord
  include Sensitive

  SUBJECTS = %w[general activities classes patufets]
  DECISIONS = %w[asked board complaint]
  # How long the Casal can show that somebody asked for it, from the last issue that they got.
  PROOF_KEPT = 3.years

  # Without one once the person was deleted: that they asked for it is still kept for a time.
  belongs_to :contact, optional: true
  belongs_to :consent, optional: true

  enum :subject, SUBJECTS.index_by(&:itself), validate: true, scopes: false, instance_methods: false
  enum :source, %w[site preferences old_site].index_by(&:itself), validate: true, prefix: true
  enum :left_because, [*DECISIONS, "dead_address", "deleted", "no_address"].index_by(&:itself), validate: {allow_nil: true}, prefix: true

  after_create :tell_postmark
  after_update :tell_postmark, if: :saved_change_to_left_at?

  validates :contact, presence: true, on: :create

  scope :current, -> { where(left_at: nil) }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  # With the text that was accepted, unless another subject still counts on it.
  def self.forget_old
    where.not(left_at: nil).where("COALESCE(last_sent_at, left_at) <= ?", PROOF_KEPT.ago).find_each.count do |subscription|
      transaction do
        subscription.destroy!
        subscription.consent&.destroy! if where(consent: subscription.consent).none?
      end
      true
    end
  end

  def self.name_of(subject, locale: I18n.locale) = I18n.t(subject, scope: "newsletter.subjects", locale:)

  def current? = left_at.nil?
  # The address is kept, because the contact can get another one, or none.
  def leave(because, at: Time.current, address: contact.email_address) = update!(left_at: at, left_because: because, left_address: address, last_sent_at: last_issue_at)

  # Nothing is asked of Postmark: without the contact nothing is sent.
  def outlive_contact
    transaction do
      update_columns contact_id: nil, left_at: left_at || Time.current, left_because: left_because || "deleted", left_address: left_address || contact.email_address, last_sent_at: last_sent_at || last_issue_at
      consent&.update_columns contact_id: nil
    end
  end

  private

  # It would remember that somebody left in a trial, and an import that brings them back tells it nothing.
  def tell_postmark = (SuppressionUpdate.ask contact.identity, subject unless test_data)

  def last_issue_at = NewsletterIssue::Batch.where(subject:).joins(:deliveries).merge(contact.newsletter_deliveries.sent).maximum(:left_at)
end
