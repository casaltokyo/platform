class Gestio::Activities::GuestListsController < Gestio::BaseController
  include OneActivity

  def show
    @list = GuestList.new(@activity)
  end
end
