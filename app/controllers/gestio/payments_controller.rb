class Gestio::PaymentsController < Gestio::BaseController
  def index
    unpaid = Booking.unpaid.includes(:attendees, :products, activity: :current_editions).reject(&:free?).sort_by { [it.pay_by, it.id] }
    @of_cancelled, unpaid = unpaid.partition { it.activity.cancelled? }
    @overdue, @unpaid = unpaid.partition(&:late_to_pay?)
    @given_up = Booking.given_up_unpaid.includes(:attendees, :products, activity: :current_editions).order(cancelled_at: :desc)
    received = Payment.money_succeeded
    @received = one_page(received.includes(:refunds, :received_by, :order_details_attachment, payable: {activity: :current_editions}).order(received_at: :desc, id: :desc), total: received.count)
    LessonPack.preload_contacts @received.map(&:payable)
  end

  def create
    booking = Booking.find(params.expect(:booking_id))
    way, received_at, seen = params.expect(:way, :received_at, :seen)

    if booking.money_came(way:, received_at:, seen:, by: Current.member, amount: params.fetch(:amount, seen))
      payment = booking.last_payment
      done = if payment.refunded.positive? then booking.activity.called_off? ? ".done_and_called_off" : ".done_and_returned"
      elsif booking.messages.money_received.exists?(payment:) then ".done_and_told"
      else ".done"
      end
      back_to_list notice: t(done, amount: helpers.yens(payment.amount))
    else
      back_to_list alert: booking.errors.map(&:message).to_sentence
    end
  end

  def destroy
    if Payment.find(params[:id]).undo_receipt
      back_to_list notice: t(".undone")
    else
      back_to_list alert: t(".not_undone")
    end
  end

  private

  def back_to_list(**) = redirect_to(url_from(params[:back]) || gestio_payments_path, status: :see_other, **)
end
