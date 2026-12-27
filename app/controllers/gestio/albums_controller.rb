class Gestio::AlbumsController < Gestio::BaseController
  before_action :find_album, only: %i[show update destroy]

  def index
    @album = Album.new
    load_albums
  end

  def show
    load_photos
  end

  def create
    @album = Album.new(album_params)

    if @album.save
      redirect_to gestio_album_path(@album), status: :see_other
    else
      load_albums
      render :index, status: :unprocessable_content
    end
  end

  def update
    if @album.update(album_params)
      redirect_to gestio_album_path(@album), status: :see_other, notice: t(".renamed")
    else
      load_photos
      render :show, status: :unprocessable_content
    end
  end

  def destroy
    @album.destroy!
    redirect_to gestio_albums_path, status: :see_other, notice: t(".deleted", name: @album.name)
  end

  private

  def find_album = @album = Album.find(params[:id])
  def load_albums = @albums = Album.with_covers(Photo.all)
  def load_photos = @photos = @album.photos.in_order.for_workspace
  def album_params = params.expect(album: [:name])
end
