class Open::BookingChangesController < Open::BaseController
  include OpenedByBookingLink

  # Each change sends a mail.
  rate_limit to: 10, within: 1.hour, only: :update, by: -> { Digest::SHA256.hexdigest(@booking.email_address.to_s) }, with: -> { show_booking alert: t("open.too_many_tries") }

  def update
    return destroy if params[:all]

    gone = @booking.pieces.select { it.id.in? Array(params[:pieces]) }
    return show_booking(alert: t(".nothing")) if gone.empty?

    @booking.take_out(*gone, reason: params[:reason]) ? show_booking(notice: t(".done")) : show_booking(alert: why_not)
  end

  def destroy
    show_booking alert: (why_not unless @booking.cancel(reason: params[:reason]))
  end
end
