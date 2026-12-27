class Gestio::Activities::CancellationsController < Gestio::BaseController
  include RecordWithTexts

  def create
    outcome = @record.cancel(by: Current.member) ? {notice: t(".done")} : {alert: t(".too_late")}
    redirect_to editor_path, status: :see_other, **outcome
  end

  def destroy
    @record.take_up_again
    redirect_to editor_path, status: :see_other, notice: t(".done")
  end
end
