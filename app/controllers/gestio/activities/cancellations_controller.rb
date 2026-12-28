class Gestio::Activities::CancellationsController < Gestio::BaseController
  include RecordWithTexts

  def create
    return redirect_to(editor_path, status: :see_other, alert: t(".too_late")) unless @record.cancel(by: Current.member)

    path = Activity::RefundList.new(@record).any? ? gestio_activity_refunds_path(@record) : editor_path
    redirect_to path, status: :see_other, notice: t(".done")
  end

  def destroy
    outcome = @record.take_up_again ? {notice: t(".done")} : {alert: t(".money_went_back")}
    redirect_to editor_path, status: :see_other, **outcome
  end
end
