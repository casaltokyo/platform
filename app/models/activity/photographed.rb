# The photos of an activity, which are in an album of its own.
module Activity::Photographed
  extend ActiveSupport::Concern

  LOOK_AT_TEXTS = "look_at_texts"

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

  # What visitors see in them stays there meanwhile.
  def live_texts_to_look_at = live_editions.select { it.missing_photo_checks(again: true).any? }

  def ask_to_look_at_texts
    return if live_texts_to_look_at.none?

    Task.ask I18n.t("gestio.import_matches.look_at_texts", locale: :ca, name:).truncate(PlanPiece::LONGEST_NAME), kind: LOOK_AT_TEXTS, about: self, responsible: current_responsible
  end
end
