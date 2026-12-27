class Gestio::PhotoRefusals::LiftingsController < Gestio::BaseController
  def create
    PhotoRefusal.find(params[:photo_refusal_id]).lift(by: Current.member)
    redirect_back_or_to gestio_photo_refusals_path, status: :see_other, notice: t(".done")
  end
end
