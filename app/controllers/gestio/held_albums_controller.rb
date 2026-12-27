# The albums with photos that came from the old site and that no member has looked at.
class Gestio::HeldAlbumsController < Gestio::BaseController
  def index
    @albums = Album.with_held_photos.with_covers(Photo.held)
  end

  def show
    @album = Album.find(params[:id])
    @photos = @album.photos.held.in_order.for_workspace
  end

  def update
    album = Album.find(params[:id])
    album.look_through shown: Array(params[:shown]), refused: Array(params[:refused])
    redirect_to gestio_held_albums_path, status: :see_other, notice: t(".done", name: album.name)
  end
end
