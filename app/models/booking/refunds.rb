# What goes back to somebody who gives up places that are paid. Until activity.refund_ends_at it goes back without
# anybody approving it, and after it they can ask.
module Booking::Refunds
  extend ActiveSupport::Concern

  included do
    has_many :refund_requests, dependent: :destroy, inverse_of: :booking
  end

  # What was paid for them and has not gone back, or 0. What went back because the activity was cancelled was for all of
  # them.
  def paid_for(pieces) = (last_payment && !refunded_for_cancelled?) ? [pieces.sum(&:amount), last_payment.can_go_back].min : 0

  def refunded_without_asking? = activity.refund_ends_at.future?
  def asks_for_money? = paid_for(pieces).positive? && !refunded_without_asking?

  # A member gave back a part, and nobody wrote down whether it was for a place that was taken out later.
  def perhaps_given_back?(payment) = pieces.any? && payment.refunds.any? { it.reason.in? Refund::BY_MEMBER }

  # The Casal changed the day, the hour or the place after the person had signed up, and before they gave it up.
  def moved? = !!(confirmed_at && activity.moved_at&.after?(confirmed_at) && !cancelled_at&.before?(activity.moved_at))

  # What the activity that was cancelled still owes to those who were coming.
  def owed_for_cancelled = paid_for(pieces)
  def refunded_for_cancelled? = payments.any? { it.refunds.any?(&:because_activity_cancelled?) }
  def give_back_all(by:) = last_payment.return_money("activity_cancelled", amount: owed_for_cancelled, by:)

  # What Refund calls: the money is on its way, or the person has to say how they want it.
  def refunded(refund) = messages.create!(kind: "refunded", refund:)
  def refund_by_hand(refund) = messages.create!(kind: "refund_by_hand", refund:)

  # The money of it had never come. The other mails that name it are about the booking, and still leave.
  def refund_withdrawn(refund)
    about = messages.where(refund:)
    about.refund_by_hand.or(about.refunded).destroy_all
    about.update_all refund_id: nil
  end

  private

  def return_money_for(gone, reason:)
    amount = paid_for(gone)
    return if amount.zero?

    if refunded_without_asking? && !perhaps_given_back?(last_payment) then last_payment.return_money("cancelled", amount:)
    elsif refunded_without_asking? || reason.present? || moved? then refund_requests.create!(payment: last_payment, amount:, reason:, moved: moved?, test_data:)
    end
  end
end
