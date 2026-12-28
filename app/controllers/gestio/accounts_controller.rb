# What each activity of a grant year brought in, cost and left.
class Gestio::AccountsController < Gestio::BaseController
  include OfGrantYear

  def show
    @accounts = @grant_year ? Activity::Accounts.in_year(@grant_year) : []
  end
end
