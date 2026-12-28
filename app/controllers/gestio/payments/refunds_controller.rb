class Gestio::Payments::RefundsController < Gestio::BaseController
  before_action do
    @payment = Payment.money_succeeded.where(payable_type: "Booking").find(params[:payment_id])
    @left = @payment.left
  end

  def new
    @refund = @payment.refunds.new(amount: @left)
  end

  def create
    amount, note, reason = params.expect(refund: %i[amount note reason]).values_at(:amount, :note, :reason)
    @refund = @payment.refund_by_member(by: Current.member, seen: params.expect(:seen), amount:, note:, reason:)
    return redirect_to(gestio_refunds_path, status: :see_other, notice: t(".done")) if @refund.persisted?

    render :new, status: :unprocessable_content
  end
end
