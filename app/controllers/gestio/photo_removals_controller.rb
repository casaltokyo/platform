class Gestio::PhotoRemovalsController < Gestio::BaseController
  # address is that of a photo, as somebody who asks for it to go can have sent it.
  def index
    return find_photo if params[:address].present?

    @removals = one_page(PhotoRemoval.newest_first, total: PhotoRemoval.count).includes(:removed_by, social_drafts: {social_post: {activity: :current_editions}})
  end

  def create
    removal = PhotoRemoval.carry_out(Photo.find(params.expect(:photo_id)), by: Current.member)
    redirect_to gestio_photo_removals_path, status: :see_other, notice: t(removal.open? ? ".still_open" : ".done")
  end

  private

  def find_photo
    key = params[:address][/\A[^?#]*/].split("/").last
    photo = (Photo::WebVersion.find_by(key:) || Photo::WebVersion.with_former_key(key))&.photo
    return redirect_to(edit_gestio_album_photo_path(photo.album_id, photo, anchor: "removal")) if photo

    redirect_to gestio_photo_removals_path, alert: t(".not_found")
  end
end
