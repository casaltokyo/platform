class Gestio::PhotoChoicesController < Gestio::BaseController
  def index
    @albums = Album.with_covers(Photo.choosable)
  end

  def show
    @album = Album.find(params[:id])
    @photos = @album.photos.choosable.in_order.for_workspace
  end
end
