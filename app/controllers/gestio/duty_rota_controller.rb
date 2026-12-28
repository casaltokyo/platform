class Gestio::DutyRotaController < Gestio::BaseController
  def show
    @rota = DutyRota.new
  end

  def update
    @rota = DutyRota.new
    @rota.save params.expect(members: {}).to_h, seen: params.expect(:seen)
    redirect_to gestio_duty_rota_path, status: :see_other, notice: t(".saved")
  rescue DutyRota::Conflict
    flash.now[:alert] = t(".conflict")
    render :show, status: :conflict
  end
end
