# Somebody has asked for a photo to go. It leaves the site at once, and the request stays open until it is also out
# of the social networks, which a member does.
class PhotoRemoval < ApplicationRecord
  # Without one, a family removed it when it deleted its account.
  belongs_to :removed_by, class_name: "Member", optional: true
  has_many :social_drafts, dependent: :nullify

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  # With every other photo that is the same picture, also one that waits to be looked at.
  def self.carry_out(photo, by:)
    transaction do
      photos = Photo.same_picture_as(Photo.where(id: photo)).to_a
      posted = SocialDraft.with_photo_out.where(photo: photos).to_a
      create!(removed_by: by, album_name: photo.album.name, test_data: photo.test_data).tap do |removal|
        posted.each { it.update! photo_removal: removal }
        photos.each(&:destroy!)
      end
    end
  end

  def open? = social_drafts.any?(&:to_take_down?)
end
