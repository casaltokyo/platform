class Gestio::Activities::BudgetsController < Gestio::BaseController
  include OneActivity

  def show
    @budget = Activity::Budget.new(@activity)
  end
end
