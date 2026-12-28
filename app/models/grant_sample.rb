# The photos of an activity that go with the report of the grant. A photo with people to look for waits until a member
# has looked, as for any other use: see PhotoCheck.
class GrantSample < ApplicationRecord
  include HasSettings

  MOST = 12

  has_settings :photo_ids

  belongs_to :activity, inverse_of: :grant_sample

  before_validation -> { self.test_data = activity.test_data }, on: :create

  validate -> { errors.add :photo_ids, :too_many, message: I18n.t("gestio.grant_samples.refusals.too_many", locale: :ca, count: MOST) if photo_ids.size > MOST }

  def self.of(activity) = create_or_find_by!(activity:)

  def photo_ids=(ids)
    super(Photo.chosen(Array(ids).compact_blank).map(&:id))
  end

  # One that was held back or deleted since is not among them.
  def photos = Photo.chosen(photo_ids).for_workspace

  # Each photo with what is still to be looked for in it.
  def checks = photos.map { PhotoCheck.of(activity, it) }
end
