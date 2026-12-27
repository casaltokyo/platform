# That a person receives one subject of the newsletter, from when they said so until they left. Whoever
# comes back gets a new row, so each one keeps where it came from and the text that was read then.
class Subscription < ApplicationRecord
  include Sensitive

  # The box of the public pages is for the first one.
  SUBJECTS = %w[general activities classes patufets]
  # These are decisions of a person. An address that is dead is not.
  FINAL = %w[asked board complaint]

  belongs_to :contact
  belongs_to :consent, optional: true

  enum :subject, SUBJECTS.index_by(&:itself), validate: true, scopes: false, instance_methods: false
  enum :source, %w[site preferences].index_by(&:itself), validate: true, prefix: true
  enum :left_because, %w[asked board complaint dead_address].index_by(&:itself), validate: {allow_nil: true}, prefix: true

  scope :current, -> { where(left_at: nil) }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  def self.name_of(subject, locale: I18n.locale) = I18n.t(subject, scope: "newsletter.subjects", locale:)

  def current? = left_at.nil?
  def leave(because, at: Time.current) = update!(left_at: at, left_because: because)
end
