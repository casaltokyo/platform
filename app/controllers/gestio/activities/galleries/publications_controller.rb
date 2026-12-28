class Gestio::Activities::Galleries::PublicationsController < Gestio::BaseController
  include OneActivity

  before_action -> { @album = @activity.album or not_found }

  # people are those whom the member has looked for in the photos of photo_ids. publish_ids are those of them that the
  # button said that it publishes: some can be on the site already, or have left it while the member was looking.
  def create
    photo_ids = Array(params[:photo_ids])
    photos = @album.photos.choosable.in_gallery.where(id: photo_ids)
    published = @album.transaction do
      PhotoCheck.pass @activity, photos, Array(params[:people]), by: Current.member
      @album.publish(photo_ids: Array(params[:publish_ids]), by: Current.member)
    end
    answer = if published
      {notice: t(".done")}
    elsif photos.any? && PhotoCheck.missing(photos.to_a).none?
      {notice: t(".looked")}
    else
      {alert: t(".changed")}
    end
    redirect_to gestio_activity_gallery_path(@activity), status: :see_other, **answer
  end

  def destroy
    @album.withdraw
    redirect_to gestio_activity_gallery_path(@activity), status: :see_other, notice: t(".done")
  end
end
