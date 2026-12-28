class Gestio::Activities::Memorandums::PhotoChecksController < Gestio::BaseController
  # For the picture and the people that were on the page, which can be others by now.
  def create
    activity = Activity.find(params[:activity_id])
    photo = Photo.chosen(params[:photo_id]).first
    PhotoCheck.pass(activity, photo, Array(params[:people]), by: Current.member) if photo
    redirect_to gestio_activity_memorandum_path(activity, anchor: "photos"), status: :see_other
  end
end
