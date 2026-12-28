class Gestio::VisibilitiesController < Gestio::BaseController
  include RecordWithTexts

  # Somebody can have refused to appear while it was hidden.
  def create
    edition = @record.live_editions.find { it.missing_photo_checks(again: true).any? }
    if edition
      redirect_to polymorphic_path([:gestio, @record, :text, :photo_check], text_language: edition.language, edition_id: edition), status: :see_other
    elsif gallery_checks.any?
      alert = t("gestio.activities.galleries.show.hidden_until_ready") if gallery_checks.none? { it.photo.ready? }
      redirect_to gestio_activity_gallery_path(@record, anchor: "photo-check"), status: :see_other, alert:
    else
      change(hidden_at: nil)
    end
  end

  def destroy = change(hidden_at: Time.current)

  private

  # Also of a photo whose sizes are not ready yet: it appears by itself when they are.
  def gallery_checks
    @_gallery_checks ||= (@record.is_a?(Activity) && @record.album) ? PhotoCheck.missing(@record.album.photos.published.with_web_versions.to_a) : []
  end

  def change(**attributes)
    saved = @record.update(attributes)
    redirect_to editor_path, status: :see_other, **(saved ? {notice: t(".done")} : {alert: @record.errors[:hidden_at].first})
  end
end
