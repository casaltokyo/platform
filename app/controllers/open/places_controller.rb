# The first step to sign up: how many come. The page of the activity shows it in a frame, because only here is it
# known how many places are left.
class Open::PlacesController < Open::BaseController
  include SignsUp

  def show
    # What this browser holds already counts as free, as in the next step.
    @booking = Booking.new(activity: @activity, browser: session[:signing_up_as])
    @numbers = numbers
  end
end
