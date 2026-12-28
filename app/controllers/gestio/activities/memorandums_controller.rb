class Gestio::Activities::MemorandumsController < Gestio::BaseController
  def show
    @activity = Activity.find(params[:activity_id])
    @sample = @activity.grant_sample || GrantSample.new(activity: @activity)
  end
end
