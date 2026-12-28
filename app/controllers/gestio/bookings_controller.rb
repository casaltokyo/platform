class Gestio::BookingsController < Gestio::BaseController
  def destroy
    booking = Booking.find(params[:id])
    outcome = booking.cancel(by: Current.member, seen: params.expect(:seen)) ? {notice: t(".done", name: helpers.booking_name(booking))} : {alert: booking.errors.map(&:message).to_sentence}
    redirect_to url_from(params[:back]) || gestio_activity_guest_list_path(booking.activity), status: :see_other, **outcome
  end
end
