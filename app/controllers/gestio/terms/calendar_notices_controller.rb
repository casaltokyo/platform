# The calendar of a term for the families. It opens the one that waits, or begins one.
class Gestio::Terms::CalendarNoticesController < Gestio::BaseController
  def create
    term = Term.find(params[:term_id])
    redirect_to gestio_guest_notice_path(GuestNotice.waiting_for(term, "calendar")), status: :see_other
  end
end
