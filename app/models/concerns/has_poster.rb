# The photo that stands for a record in the lists and in what social networks show. Included after
# Addressed, whose records have none.
module HasPoster
  extend ActiveSupport::Concern

  included do
    belongs_to :poster, -> { listed.choosable }, class_name: "Photo", optional: true

    # A photo of a gallery is asked about here too. One that nobody has said to be of an activity is not.
    validate -> { errors.add :poster_id, :people, message: I18n.t("gestio.activities.refusals.poster_people", locale: :ca) if poster && PhotoCheck.missing([poster]).any? },
      on: :update, if: :poster_id_changed?
  end

  def picture = poster

  def poster_id=(id)
    super(Photo.kept(id.presence).first&.id)
  end
end
