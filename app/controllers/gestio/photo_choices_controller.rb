# What the photo picker shows inside its window: the albums, and the photos of one.
class Gestio::PhotoChoicesController < Gestio::BaseController
  def index
    @albums = Album.listed(Photo.choosable)
  end

  def show
    @album = Album.find(params[:id])
    @photos = @album.photos.choosable.in_order.with_web_versions
  end
end
