class Gestio::GrantReportsController < Gestio::BaseController
  include OfGrantYear

  def show
    @report = GrantReport.new(@grant_year) if @grant_year
  end
end
