class Gestio::Incidents::ClosuresController < Gestio::BaseController
  def create
    Incident.unsolved.find(params[:incident_id]).close
    redirect_to gestio_incidents_path, status: :see_other, notice: t(".closed")
  end
end
