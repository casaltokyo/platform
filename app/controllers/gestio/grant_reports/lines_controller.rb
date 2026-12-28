class Gestio::GrantReports::LinesController < Gestio::BaseController
  include OfGrantYear

  def show
    @report = GrantReport.new(@grant_year || not_found)
    @line = @report.line(params[:name]) || not_found
  end
end
