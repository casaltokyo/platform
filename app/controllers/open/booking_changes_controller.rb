class Open::BookingChangesController < Open::BaseController
  include OpenedByBookingLink

  def update
    gone = @booking.pieces.select { it.id.in? Array(params[:pieces]) }
    return show_booking(alert: t(".nothing")) if gone.empty?

    @booking.take_out(*gone) ? show_booking(notice: t(".done")) : show_booking(alert: why_not)
  end

  def destroy
    show_booking alert: (why_not unless @booking.cancel)
  end
end
