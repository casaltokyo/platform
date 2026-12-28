class Gestio::Activities::Galleries::PublicationsController < Gestio::BaseController
  include OneActivity

  before_action -> { @album = @activity.album or not_found }

  # people are those whom the member has looked for in these photos.
  def create
    photo_ids = Array(params[:photo_ids])
    published = @album.transaction do
      PhotoCheck.pass @activity, @album.to_publish.where(id: photo_ids), Array(params[:people]), by: Current.member
      @album.publish(photo_ids:, by: Current.member)
    end
    redirect_to gestio_activity_gallery_path(@activity), status: :see_other, **(published ? {notice: t(".done")} : {alert: t(".changed")})
  end

  def destroy
    @album.withdraw
    redirect_to gestio_activity_gallery_path(@activity), status: :see_other, notice: t(".done")
  end
end
