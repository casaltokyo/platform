class Open::BookingConfirmationsController < Open::BaseController
  include OpenedByBookingLink

  def create
    # The page of an offer is also the last step.
    confirmed = (!@booking.offer_ends_at || @booking.accept) && @booking.confirm(way_to_pay: params[:way_to_pay], seen: params[:seen], consent: params[:consent])
    show_booking alert: (why_not unless confirmed)
  end
end
