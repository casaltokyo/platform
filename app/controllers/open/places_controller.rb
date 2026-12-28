# The first step to sign up: how many come. The page of the activity shows it in a frame, because only here is it
# known how many places are left.
class Open::PlacesController < Open::BaseController
  include SignsUp

  # The way in for a family that has saved its children. It comes back here.
  before_action -> { ask_to_sign_in }, if: -> { params[:entra] && !Current.identity }

  def show
    # What this browser holds already counts as free, as in the next step.
    @booking = Booking.new(activity: @activity, browser: session[:signing_up_as], asked_by: Current.identity)
    @ticked = sent_children
    @numbers = numbers
  end
end
