class Gestio::PartsController < Gestio::BaseController
  def index
    @parts = Part.list
  end

  def update
    part = Part[params[:name]]

    if params.expect(:on) == "0"
      part.switch_off
      redirect_to gestio_parts_path, status: :see_other, notice: t(".off", part: part.label)
    elsif part.switch_on
      redirect_to gestio_parts_path, status: :see_other, notice: t(".on", part: part.label)
    else
      redirect_to gestio_parts_path, status: :see_other, alert: t(".refused", part: part.label, reason: part.errors.full_messages.to_sentence)
    end
  end
end
