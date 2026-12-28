class Gestio::Activities::CancellationsController < Gestio::BaseController
  include RecordWithTexts

  def create
    cancelled = @record.cancel(by: Current.member)
    return redirect_to(gestio_activity_refunds_path(@record), status: :see_other, notice: t(".done")) if cancelled && Activity::RefundList.new(@record).any?

    redirect_to editor_path, status: :see_other, **(cancelled ? {notice: t(".done")} : {alert: t(".too_late")})
  end

  def destroy
    outcome = @record.take_up_again ? {notice: t(".done")} : {alert: t(".money_went_back")}
    redirect_to editor_path, status: :see_other, **outcome
  end
end
