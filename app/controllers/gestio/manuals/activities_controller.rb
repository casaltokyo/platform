# The activity of this year: that of last time on another day, with what the manual says now.
class Gestio::Manuals::ActivitiesController < Gestio::BaseController
  def create
    manual = Manual.find(params[:manual_id])
    copy = manual.series.last_activity.duplicate(by: Current.member, starts_at: params.expect(:starts_at))
    redirect_to gestio_activity_tasks_path(copy), status: :see_other, notice: t(".created")
  end
end
