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

  # An album that is there already can become the gallery. It is looked for inside the lock, because another
  # activity can take it meanwhile.
  def begin_gallery(with: nil)
    with_lock do
      next album if album

      shown_name = name&.truncate(80) || I18n.t("gestio.records.untitled", locale: :ca)
      (Album.without_activity.find_by(id: with) || Album.new(name: "#{shown_name} (#{I18n.l starts_at.to_date, locale: :ca})", test_data:)).tap { it.update! activity: self }
    end
  end

  def photo_refusals(photo) = Activity::RefusalSearch.new(self).since(photo.created_at)

  # Whoever is in the photos and videos of its texts was there.
  def activity_photographed = self
end
