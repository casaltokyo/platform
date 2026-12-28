# That a person receives one subject of the newsletter, from when they said so until they left. Whoever
# comes back gets a new row, so each one keeps where it came from and the text that was read then.
class Subscription < ApplicationRecord
  include Sensitive

  SUBJECTS = %w[general activities classes patufets]
  DECISIONS = %w[asked board complaint]

  belongs_to :contact
  belongs_to :consent, optional: true

  enum :subject, SUBJECTS.index_by(&:itself), validate: true, scopes: false, instance_methods: false
  enum :source, %w[site preferences old_site].index_by(&:itself), validate: true, prefix: true
  enum :left_because, [*DECISIONS, "dead_address", "no_address"].index_by(&:itself), validate: {allow_nil: true}, prefix: true

  after_create -> { SuppressionUpdate.ask contact.identity, subject }
  after_update -> { SuppressionUpdate.ask contact.identity, subject }, if: :saved_change_to_left_at?

  scope :current, -> { where(left_at: nil) }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  def self.name_of(subject, locale: I18n.locale) = I18n.t(subject, scope: "newsletter.subjects", locale:)

  def current? = left_at.nil?
  # The address is kept, because the contact can get another one, or none.
  def leave(because, at: Time.current, address: contact.email_address) = update!(left_at: at, left_because: because, left_address: address)
end
