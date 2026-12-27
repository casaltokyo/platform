class Gestio::GrantYearsController < Gestio::BaseController
  def index
    show_list
  end

  def create
    year = GrantYear.beginning_in(Integer(params.expect(:year), 10))
    redirect_to gestio_grant_years_path, status: :see_other, notice: t(".created", name: year.name)
  end

  def update
    year = GrantYear.find(params[:id])
    return show_list(typed: year, status: :unprocessable_content) unless year.save_settings(params.expect(grant_year: %i[rate rate_option]), read: params[:settings_read], by: Current.member)

    redirect_to gestio_grant_years_path, status: :see_other, notice: t(".saved", name: year.name)
  end

  private

  # What was typed and not saved stays in the form of its year.
  def show_list(typed: nil, **)
    @grant_years = GrantYear.newest_first.includes(:standing_activities).map { (it == typed) ? typed : it }
    @next = GrantYear.next_to_create
    render(:index, **)
  end
end
