class Gestio::Activities::GuestListsController < Gestio::BaseController
  include OneActivity

  def show
    @list = GuestList.new(@activity)
    @access_records = AccessRecord.where(attendee: Attendee.where(booking: @activity.bookings)).includes(:member, :identity, attendee: :booking).newest_first.limit(Gestio::FamiliesController::LATEST)
  end
end
