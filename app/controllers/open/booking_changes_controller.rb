class Open::BookingChangesController < Open::BaseController
  include OpenedByBookingLink

  # Each change sends a mail.
  rate_limit to: 10, within: 1.hour, only: :update, by: -> { Digest::SHA256.hexdigest(@booking.email_address.to_s) }, with: -> { show_booking alert: t("open.too_many_tries") }

  # The date to get everything back can have passed since the page was opened, and nobody has read that yet.
  before_action { show_booking alert: t("activerecord.errors.models.booking.attributes.base.changed_meanwhile") if @booking.asks_for_money? && !params[:late] }

  def update
    return destroy if params[:all]

    # Also those that were taken out since the page was opened, so that take_out refuses the change.
    gone = [*@booking.attendees, *@booking.products].select { it.id.in? Array(params[:pieces]) }
    return show_booking(alert: t(".nothing")) if gone.empty?

    @booking.take_out(*gone, reason: params[:reason]) ? show_booking(notice: t(".done")) : show_booking(alert: why_not)
  end

  def destroy
    show_booking alert: (why_not unless @booking.cancel(seen: params.expect(:state), reason: params[:reason]))
  end
end
