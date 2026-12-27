# What an activity and its manual have, side by side. Each one can take from the other what it has not.
class Gestio::Activities::ManualsController < Gestio::BaseController
  include OneActivity

  before_action -> { @manual = @activity.manual }

  def show
  end

  def create
    @manual ? @manual.take(chosen(from: @activity, to: @manual)) : Manual.of(@activity.series, from: @activity)
    redirect_to gestio_activity_manual_path(@activity), status: :see_other, notice: t(".done")
  end

  def update
    @activity.take chosen(from: @manual, to: @activity)
    redirect_to gestio_activity_manual_path(@activity), status: :see_other, notice: t(".done")
  end

  private

  # Only among those that are missing, so that a form that is sent again adds nothing.
  def chosen(from:, to:) = to.lacking(from).select { helpers.dom_id(it).in? params.fetch(:pieces, []) }
end
