class Gestio::HeldAlbumsController < Gestio::BaseController
  before_action :find_album, only: %i[show update]

  def index
    @albums = Album.with_held_photos.with_covers(Photo.held)
  end

  def show
    @photos = @album.photos.held.in_order.for_workspace.includes(photo_upload: :photo_sender)
  end

  def update
    @album.look_through shown: Array(params[:shown]), refused: Array(params[:refused])
    redirect_to gestio_held_albums_path, status: :see_other, notice: t(".done", name: @album.name)
  end

  private

  def find_album = @album = Album.find(params[:id])
end
