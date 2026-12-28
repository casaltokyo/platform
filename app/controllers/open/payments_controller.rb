# Where a booking is paid.
class Open::PaymentsController < Open::PayingController
  # Only the message of Stripe to the server confirms a booking, some seconds after the person has paid.
  def show
    @waiting = @booking.paying?
    redirect_to_link if !@waiting && opened_by_link?
  end

  # The way back has an address of its own, because the script of Stripe can read what the page to pay links to.
  def leave = opened_by_link? ? redirect_to_link : redirect_to(path_to_wait, status: :see_other)

  private

  def find_payable
    @payable = @booking = Booking.find_by(id: session[:paying])
    redirect_to booking_path, status: :see_other if @booking.nil? || @booking.activity.finished?
  end

  def path_to_wait = payment_check_path
  def paid_already? = @booking.confirmed?
  def begin_payment = @booking.begin_payment(params[:way], seen: params[:seen])
  def door_url(**) = payment_door_url(secret: token, **)

  # The address of the door reaches Stripe, so whoever came in through it does not get the link of the booking, which
  # can cancel it: they see how it is, and no more.
  def opened_by_link? = session[:paying_by_link] == @booking.id
  helper_method :opened_by_link?

  def redirect_to_link = redirect_to(booking_path(secret: @booking.secret), status: :see_other)
end
