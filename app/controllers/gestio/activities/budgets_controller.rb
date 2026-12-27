class Gestio::Activities::BudgetsController < Gestio::BaseController
  def show
    @activity = Activity.dated.find(params[:activity_id])
    @budget = Activity::Budget.new(@activity)
  end
end
