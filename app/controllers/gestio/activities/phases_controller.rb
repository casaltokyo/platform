class Gestio::Activities::PhasesController < Gestio::BaseController
  include RecordWithTexts

  def update
    phase = params.expect(:phase)
    if @record.enter(phase, by: Current.member)
      redirect_to editor_path, status: :see_other, notice: t(phase, scope: "gestio.activities.phases.done")
    else
      redirect_to editor_path, status: :see_other, alert: @record.errors[:phase].first
    end
  end
end
