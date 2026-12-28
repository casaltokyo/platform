class Open::BookingConfirmationsController < Open::BaseController
  include OpenedByBookingLink

  def create
    # The page of an offer is also the last step.
    ready = !@booking.offer_ends_at || @booking.accept
    if ready && params[:way_to_pay] == Activity::Places::ONLINE && !@booking.confirmed?
      return show_booking(alert: why_not) unless @booking.go_to_pay(seen: params[:seen], consent: params[:consent])

      session[:paying] = session[:paying_by_link] = @booking.id
      redirect_to new_payment_path, status: :see_other
    else
      confirmed = ready && @booking.confirm(way_to_pay: params[:way_to_pay], seen: params[:seen], consent: params[:consent])
      show_booking alert: (why_not unless confirmed)
    end
  end
end
