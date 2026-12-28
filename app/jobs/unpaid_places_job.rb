class UnpaidPlacesJob < ApplicationJob
  def perform
    Booking.remind_to_pay
    Activity.ask_about_unpaid_places
  end
end
