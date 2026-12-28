class Gestio::Payments::RefundsController < Gestio::BaseController
  before_action { @payment = Payment.money_succeeded.where(payable_type: Payable::TYPES).find(params[:payment_id]) }

  def new
    @left = @payment.left
    @refund = @payment.refunds.new(amount: @left)
  end

  def create
    amount, note, reason = params.expect(refund: %i[amount note reason]).values_at(:amount, :note, :reason)
    @refund = @payment.refund_by_member(by: Current.member, seen: params.expect(:seen), amount:, note:, reason:)
    return redirect_to(gestio_refunds_path, status: :see_other, notice: t(".done")) if @refund.persisted?

    # Read after the lock: somebody else can have given back a part meanwhile.
    @left = @payment.left
    render :new, status: :unprocessable_content
  end
end
