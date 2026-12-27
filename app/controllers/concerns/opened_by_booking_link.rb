# For what is done from the page of one booking, whose secret every form sends again.
module OpenedByBookingLink
  extend ActiveSupport::Concern

  included do
    before_action { @booking = Booking.from_link(params[:secret]) or redirect_to(booking_path, status: :see_other) }
  end

  private

  def show_booking(**) = redirect_to(booking_path(secret: params[:secret]), status: :see_other, **)
  def why_not = @booking.errors.full_messages.first
end
