class Gestio::Activities::RefundsController < Gestio::BaseController
  before_action { @list = Activity::RefundList.new(Activity.find(params[:activity_id])) }

  def show
    @missing = @list.missing_at_stripe
  rescue ApplicationGateway::Failure
    # The member can still confirm: a refund that finds no money waits, and says so.
    @missing = nil
  end

  def create
    if @list.confirm(by: Current.member, seen: params.expect(:seen))
      redirect_to gestio_refunds_path, status: :see_other, notice: t(".done")
    elsif Activity::RefundList.new(@list.activity.reload).bookings.empty?
      redirect_to gestio_refunds_path, status: :see_other, notice: t(".nothing_left")
    else
      redirect_to gestio_activity_refunds_path(@list.activity), status: :see_other, alert: t(".changed")
    end
  end
end
