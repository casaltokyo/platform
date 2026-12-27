class Gestio::Incidents::RetriesController < Gestio::BaseController
  def create
    incident = Incident.unsolved.find(params[:incident_id])

    if incident.retryable?
      incident.try_again
      redirect_to gestio_incidents_path, status: :see_other, notice: t(".started")
    else
      redirect_to gestio_incidents_path, status: :see_other, alert: t(".impossible")
    end
  end
end
