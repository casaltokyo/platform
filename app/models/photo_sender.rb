# Somebody who sends photos of an activity with its link. The name is for members alone. Whoever has the secret can
# send photos in this name while the link is open.
class PhotoSender < ApplicationRecord
  LONGEST_NAME = 100

  include Sensitive

  sensitive :name

  belongs_to :personal_link, optional: true
  has_many :photo_uploads, dependent: :restrict_with_exception

  normalizes :name, with: -> { it.squish }

  validates :name, presence: true, on: :create
  validates :name, length: {maximum: LONGEST_NAME}

  generates_token_for :sending

  class << self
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

  def secret = generate_token_for(:sending)
  def activity = personal_link.subject
end
