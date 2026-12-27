# The first step to sign up: how many come. The page of the activity shows it in a frame, because only here is it
# known how many places are left.
class Open::PlacesController < Open::BaseController
  include SignsUp

  def show
    @capacity = Activity::Capacity.of(@activity)
    @numbers = numbers
  end
end
