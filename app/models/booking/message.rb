# A mail about a booking. It is a row, so that it is not lost when its worker is killed.
class Booking::Message < ApplicationRecord
  include Claimable
  include Sensitive

  belongs_to :booking, inverse_of: :messages
  belongs_to :payment, optional: true
  belongs_to :refund, optional: true
  belongs_to :refund_request, optional: true

  enum :kind, %w[confirmation change waiting offer cancellation money_received payment_returned refunded refund_by_hand refund_refused payment_reminder goes_ahead called_off].index_by(&:itself), validate: true

  # What it says can be over before it leaves: a place in the list that was offered at once, or an offer that ended.
  def current?
    return true if payment_returned? || refund_refused?
    return refund.given_back? if refunded?
    return refund.to_give_by_hand? if refund_by_hand?
    return cancellation? || (called_off? && booking.confirmed?) if booking.activity.cancelled?

    case kind
    # The law asks for the details of what was paid, also once it is over.
    when "confirmation" then booking.confirmed? && (paid || !booking.activity.finished?)
    when "goes_ahead" then booking.confirmed? && !booking.activity.finished?
    when "money_received" then booking.confirmed? && payment.money_succeeded?
    when "payment_reminder" then booking.unpaid? && !booking.late_to_pay?
    when "change" then !booking.over? && !booking.activity.finished?
    when "waiting" then booking.waiting? && booking.activity.sign_up_state == :open
    when "offer" then (booking.offered? || booking.held?) && booking.offer_open?
    when "cancellation" then booking.cancelled?
    end
  end

  private

  def work
    BookingMailer.with(booking:, payment: paid, refund:, refund_request:).public_send(kind).deliver_now if current?
  end

  # Nothing of a receipt that was undone meanwhile.
  def paid = (payment if payment&.money_succeeded?)
end
