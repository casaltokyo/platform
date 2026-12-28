class Gestio::GuidesController < Gestio::BaseController
  def index
    @guides = Guide.all
  end

  def show
    @guide = Guide.find(params[:id])
  end
end
