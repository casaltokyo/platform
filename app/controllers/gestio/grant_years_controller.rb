class Gestio::GrantYearsController < Gestio::BaseController
  def index
    @grant_years = GrantYear.newest_first.includes(:standing_activities)
    @next = GrantYear.next_to_create
  end

  def create
    year = GrantYear.beginning_in(Integer(params.expect(:year), 10))
    redirect_to gestio_grant_years_path, status: :see_other, notice: t(".created", name: year.name)
  end
end
