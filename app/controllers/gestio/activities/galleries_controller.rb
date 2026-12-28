class Gestio::Activities::GalleriesController < Gestio::BaseController
  include OneActivity

  before_action -> { @album = @activity.album or redirect_to(gestio_activity_gallery_path(@activity), status: :see_other) }, only: :update

  def show
    @album = @activity.album
    load_photos if @album
  end

  # Its photos can be in an album already.
  def create
    @activity.with_lock do
      next if @activity.album

      # Inside the lock, because another activity can take the album meanwhile.
      album = Album.without_activity.find_by(id: params[:album_id]) || Album.new(name: "#{helpers.record_name(@activity).truncate(80)} (#{helpers.l @activity.starts_at.to_date})", test_data: @activity.test_data)
      album.update! activity: @activity
    end
    redirect_to gestio_activity_gallery_path(@activity), status: :see_other
  end

  def update
    offered = Array(params[:offered])
    picked = params.key?(:pick_all) ? offered : Array(params[:picked])
    unless @album.pick(picked, offered:, photographer: params.expect(album: [:photographer])[:photographer])
      load_photos
      return render :show, status: :unprocessable_content
    end
    return back_to_gallery(notice: t(".saved")) unless params.key?(:publish)
    return back_to_gallery(notice: t("gestio.activities.galleries.publications.create.done")) if @album.publish(photo_ids: picked, by: Current.member)

    # Nothing was new, or somebody has to be looked for first, which takes a photo that can be seen.
    checks = @activity.visible? ? PhotoCheck.missing(@album.to_publish.with_web_versions.to_a) : []
    return back_to_gallery(anchor: "photo-check") if checks.any? { it.photo.ready? }

    back_to_gallery notice: t(checks.any? ? ".not_ready" : ".saved")
  end

  private

  def back_to_gallery(anchor: nil, **) = redirect_to(gestio_activity_gallery_path(@activity, anchor:), status: :see_other, **)

  def load_photos
    @photos = @album.photos.choosable.in_order.for_workspace
    @waiting = @album.to_publish.for_workspace.to_a
    # Also of those that visitors see already: somebody can have refused since, or want one of them as a poster.
    @checks = PhotoCheck.missing(@album.photos.choosable.in_gallery.in_order.for_workspace.to_a)
    @published = @album.photos.published.count
  end
end
