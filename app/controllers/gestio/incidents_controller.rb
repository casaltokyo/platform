class Gestio::IncidentsController < Gestio::BaseController
  def index
    @incidents = Incident.unsolved.includes(:record).order(updated_at: :desc)
  end
end
