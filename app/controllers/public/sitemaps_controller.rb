class Public::SitemapsController < Public::BaseController
  def show
    @records = RecordWithTexts::KINDS.select(&:on_site?).flat_map { it.listed.includes(:current_address, :live_editions).select(&:visible?) }
    with_photos = Album.listed.where(id: Photo.listed.published.with_logo.select(:album_id)).pluck(:activity_id)
    @with_gallery = @records.grep(Activity).select { it.id.in? with_photos }
  end
end
