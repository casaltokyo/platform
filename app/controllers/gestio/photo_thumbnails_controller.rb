# A page asks here for the photos that were not ready when it was opened.
class Gestio::PhotoThumbnailsController < Gestio::BaseController
  def index
    @photos = Photo.where(id: params[:ids]).settled.for_workspace
    render formats: :turbo_stream
  end
end
