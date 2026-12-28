class Gestio::Activities::PhotoLinksController < Gestio::BaseController
  include OneActivity

  def create
    @activity.open_photo_link by: Current.member
    redirect_to gestio_activity_gallery_path(@activity, anchor: "photo-link"), status: :see_other, notice: t(".made")
  end

  def destroy
    @activity.photo_link&.cancel by: Current.member
    redirect_to gestio_activity_gallery_path(@activity, anchor: "photo-link"), status: :see_other, notice: t(".cancelled")
  end
end
