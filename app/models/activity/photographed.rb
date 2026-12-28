# The photos of an activity, which are in an album of its own.
module Activity::Photographed
  extend ActiveSupport::Concern

  included do
    has_one :album, -> { listed }
    has_many :photo_checks, dependent: :delete_all

    before_destroy -> { album&.leave_activity }
  end

  # The Catalan path. LanguageHelper#address_in gives it in another language.
  def gallery_path = "#{path}/fotos"

  def photo_refusals(photo) = Activity::RefusalSearch.new(self).since(photo.created_at)

  # Whoever is in the photos and videos of its texts was there.
  def activity_photographed = self
end
