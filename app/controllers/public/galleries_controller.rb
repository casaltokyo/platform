class Public::GalleriesController < Public::BaseController
  before_action :find_gallery, only: :show

  Listed = Data.define(:activity, :cover)

  # One of an activity whose photos are not ready yet waits.
  def index
    covers = Photo.listed.with_web_versions.where(id: Photo.published.with_logo.group(:album_id).minimum(:id).values).index_by(&:album_id)
    activities = Activity.listed.announced.where(kind_name: Activity::Kind.names(&:page?)).with_live_edition
      .joins(:album).merge(Album.published).includes(:live_editions, :current_address, :album).order(starts_at: :desc, id: :desc)
    @years = activities.filter_map { |activity| covers[activity.album.id]&.then { Listed.new(activity:, cover: it) } }.group_by { it.activity.starts_at.year }
  end

  def show
    @photos = @record.album.shown_photos.to_a
    @cover = @photos.first or not_found
  end

  private

  # At the address of the activity, also at a former one.
  def find_gallery
    address = Address.leading_from("/activitats/#{params[:slug]}")
    path = address&.destination
    @record = address.owner if path
    return not_found unless @record.is_a?(Activity) && @record.album&.published_at

    here = @record.gallery_path
    return redirect_to(helpers.address_in(I18n.locale, here), status: :moved_permanently) unless Address.catalan(Address.decode(request.path)) == here

    @edition = @record.edition_for(I18n.locale)
  end

  def languages_here = @record ? super.select { @record.live_edition it } : super
end
