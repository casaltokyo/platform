# What an activity and its manual have, side by side. Each one can take from the other what it has not.
class Gestio::Activities::ManualsController < Gestio::BaseController
  include OneActivity

  before_action -> { @manual = @activity.manual }

  def show
  end

  def create
    Manual.of @activity.series, from: @activity
    redirect_to gestio_activity_manual_path(@activity), status: :see_other, notice: t(".done")
  end

  def update
    return redirect_to(gestio_activity_manual_path(@activity), status: :see_other, alert: t(".gone")) unless @manual

    if params.expect(:to) == "manual"
      transfer from: @activity, to: @manual
      notice = t(".manual_has_it")
    else
      transfer from: @manual, to: @activity
      notice = t(".activity_has_it")
    end
    redirect_to gestio_activity_manual_path(@activity), status: :see_other, notice:
  end

  private

  # Only among those that are missing, so that a form that is sent again adds nothing.
  def transfer(from:, to:)
    to.with_lock { to.take to.lacking(from).select { helpers.dom_id(it).in? params.fetch(:pieces, []) } }
  end
end
