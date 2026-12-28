class Gestio::Activities::GalleriesController < Gestio::BaseController
  include OneActivity

  before_action -> { @album = @activity.album or redirect_to(gestio_activity_gallery_path(@activity), status: :see_other) }, only: :update

  def show
    @album = @activity.album
    load_photos if @album
  end

  # Its photos can be in an album already.
  def create
    album = Album.without_activity.find_by(id: params[:album_id]) || Album.new(name: "#{helpers.record_name(@activity).truncate(80)} (#{helpers.l @activity.starts_at.to_date})", test_data: @activity.test_data)
    @activity.with_lock { album.update! activity: @activity } unless @activity.album
    redirect_to gestio_activity_gallery_path(@activity), status: :see_other
  end

  def update
    offered = Array(params[:offered])
    picked = params.key?(:pick_all) ? offered : Array(params[:picked])
    unless @album.pick(picked, offered:, photographer: params.expect(album: [:photographer])[:photographer])
      load_photos
      return render :show, status: :unprocessable_content
    end
    return redirect_to(gestio_activity_gallery_path(@activity), status: :see_other, notice: t(".saved")) unless params.key?(:publish)

    return redirect_to(gestio_activity_gallery_path(@activity), status: :see_other, notice: t("gestio.activities.galleries.publications.create.done")) if @album.publish(photo_ids: picked, by: Current.member)

    # Nothing was new, or somebody has to be looked for first.
    still_waiting = @album.to_publish.any?
    redirect_to gestio_activity_gallery_path(@activity, anchor: ("photo-check" if still_waiting)), status: :see_other, notice: (t(".saved") unless still_waiting)
  end

  private

  def load_photos
    @photos = @album.photos.choosable.in_order.for_workspace
    @waiting = @album.to_publish.for_workspace.to_a
    @checks = PhotoCheck.missing(@waiting)
    @published = @album.photos.published.count
  end
end
