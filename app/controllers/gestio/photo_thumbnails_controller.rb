# A page asks here for the photos whose sizes were not made yet when it was opened.
class Gestio::PhotoThumbnailsController < Gestio::BaseController
  def index
    @photos = Photo.where(id: params[:ids], state: %w[done failed]).for_workspace
    render formats: :turbo_stream
  end
end
