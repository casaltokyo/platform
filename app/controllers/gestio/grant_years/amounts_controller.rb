# What was granted for each line, and what has to be justified.
class Gestio::GrantYears::AmountsController < Gestio::BaseController
  def update
    @grant_year = GrantYear.find(params[:grant_year_id])
    saved = @grant_year.save_settings(params.expect(grant_year: [:rate, :rate_option, *GrantYear::AMOUNTS]), read: params[:settings_read], by: Current.member)
    return redirect_to gestio_grant_report_path(any: @grant_year.starts_on.year), status: :see_other, notice: t(".saved") if saved

    @grant_years = GrantYear.newest_first.to_a
    @report = GrantReport.new(GrantYear.find(@grant_year.id))
    render "gestio/grant_reports/show", status: :unprocessable_content
  end
end
