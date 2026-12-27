class Gestio::Activities::SuppliesController < Gestio::BaseController
  def show
    @activity = Activity.dated.find(params[:activity_id])
    @people = @activity.people_expected
  end
end
