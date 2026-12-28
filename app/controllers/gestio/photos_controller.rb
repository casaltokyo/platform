class Gestio::PhotosController < Gestio::BaseController
  before_action :find_album
  before_action :find_photo, only: %i[edit update destroy]

  # The browser sends the pictures one by one, each to add to the page, or all together when it has no
  # JavaScript.
  def create
    pictures = Array(params[:pictures]).grep(ActionDispatch::Http::UploadedFile)
    photos = pictures.map { |picture| @album.photos.create(picture:) }
    @saved, @refused = photos.partition(&:persisted?)

    respond_to do |format|
      format.turbo_stream
      format.html do
        page = (params[:choosing] == "gallery") ? gestio_activity_gallery_path(@album.activity) : gestio_album_path(@album)
        redirect_to page, status: :see_other, notice: (t(".saved", count: @saved.size) if @saved.any?),
          alert: @refused.flat_map { it.errors.full_messages }.first(5).join(" ").presence
      end
    end
  end

  def edit
  end

  def update
    if @photo.update(params.expect(photo: %i[description_ca description_ja photographer]))
      redirect_to gestio_album_path(@album, anchor: helpers.dom_id(@photo)), status: :see_other, notice: t(".saved")
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @photo.destroy!
    redirect_to gestio_album_path(@album), status: :see_other, notice: t(".deleted")
  end

  private

  def find_album = @album = Album.find(params[:album_id])
  def find_photo = @photo = @album.photos.find(params[:id])
end
