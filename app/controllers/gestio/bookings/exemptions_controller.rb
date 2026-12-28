class Gestio::Bookings::ExemptionsController < Gestio::BaseController
  def create
    booking = Booking.find(params[:booking_id])
    outcome = booking.make_free(seen: params.expect(:seen)) ? {notice: t(".done", name: helpers.booking_name(booking))} : {alert: booking.errors.map(&:message).to_sentence}
    redirect_to gestio_activity_guest_list_path(booking.activity), status: :see_other, **outcome
  end
end
