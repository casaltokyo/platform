# The details of a session for the families, before the platform prepares them by itself.
class Gestio::Activities::DetailsNoticesController < Gestio::BaseController
  include OneActivity

  def create
    return head(:not_found) unless @activity.for_families?

    redirect_to gestio_guest_notice_path(GuestNotice.waiting_for(@activity, "details")), status: :see_other
  end
end
