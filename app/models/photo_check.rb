# Somebody has looked at a photo of an activity and none of those who do not want to appear is in it. It counts
# until one more of them does not want to.
class PhotoCheck < ApplicationRecord
  belongs_to :activity
  belongs_to :photo
  belongs_to :checked_by, class_name: "Member"

  attribute :people, default: -> { [] }

  def self.of(activity, photo) = find_or_initialize_by(activity:, photo:)

  # keys are those of the people that the member had on the page. One of a page that is old enough can name
  # somebody who is not among them any more.
  def self.pass(activity, photo, keys, by:)
    activity.with_lock do
      check = of(activity, photo)
      check.update! people: check.people | (keys & activity.photo_refusals(photo).map(&:key)), checked_by: by
    end
  end

  # Those that nobody has looked for in this photo yet.
  def missing = @_missing ||= activity.photo_refusals(photo).reject { it.key.in? people }
  def needed? = missing.any?
end
