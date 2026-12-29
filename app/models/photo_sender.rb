# Somebody who sends photos of an activity with its link. The name is for members alone. Whoever has the secret can
# send photos in this name while the link is open.
class PhotoSender < ApplicationRecord
  LONGEST_NAME = 100
  # What the board has to publish first.
  LEGAL_TEXTS = %w[photo_sending data_abroad privacy]

  include Sensitive

  sensitive :name

  belongs_to :personal_link, optional: true
  has_many :consents, dependent: :destroy
  has_many :photo_uploads, dependent: :restrict_with_exception

  normalizes :name, with: -> { it.squish }

  validates :name, presence: true, on: :create
  validates :name, length: {maximum: LONGEST_NAME}

  generates_token_for :sending

  class << self
    def unpublished_texts = LEGAL_TEXTS.map { LegalText.of it }.reject { it.edition_for I18n.locale }

    def open(secret)
      sender = find_by_token_for(:sending, secret)
      sender if sender && PersonalLink.usable.exists?(id: sender.personal_link_id)
    end

    # Those who sent nothing, or whose photos are all gone, once their link has ended. Of the others the photos stay, and
    # the name goes.
    def forget_old
      where.missing(:photo_uploads).and(where(personal_link: nil).or(where.not(personal_link: PersonalLink.usable))).destroy_all.size +
        where(created_at: ..Retention::PARTICIPATION.ago).where.not(name: nil).update_all(name: nil, updated_at: Time.current)
    end
  end

  # False, and nothing is kept, when something is missing.
  def send_in(questions:, answer:)
    transaction do
      next false unless save
      next true if Consent.give(self, questions, answer:, form: "photos")

      errors.add :base, :consent, message: I18n.t("open.consents.missing")
      raise ActiveRecord::Rollback
    end || false
  end

  # What was accepted is still what the board publishes.
  def accepted? = consents.any? && consents.all?(&:current?)

  def secret = generate_token_for(:sending)
  def activity = personal_link.subject
end
