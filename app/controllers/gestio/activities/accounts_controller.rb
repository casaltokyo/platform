# Also of the two activities of each grant year that have no date.
class Gestio::Activities::AccountsController < Gestio::BaseController
  def show
    @activity = Activity.find(params[:activity_id])
    @accounts = Activity::Accounts.of([@activity]).sole
  end
end
