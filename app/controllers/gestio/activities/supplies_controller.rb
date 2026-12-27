class Gestio::Activities::SuppliesController < Gestio::BaseController
  include OneActivity

  def show
    @people = @activity.people_expected
  end
end
