# What somebody pays online: a booking or a donation. Payment says what else it defines. The page to pay asks for
# ready_to_pay?, and paid_for_in_words names it for the board.
module Payable
  extend ActiveSupport::Concern

  included do
    has_many :payments, as: :payable, dependent: :restrict_with_exception

    # Opens the page to pay. It goes through Stripe when somebody comes back from PayPay or from their bank, so it
    # lasts less than the link of the booking.
    generates_token_for :paying, expires_in: 1.hour
  end

  # Before a list for the board shows what each of these payments was for.
  def self.load_for(payments)
    ActiveRecord::Associations::Preloader.new(records: payments, associations: :payable).call
    ActiveRecord::Associations::Preloader.new(records: payments.map(&:payable).grep(Booking), associations: {activity: :current_editions}).call
  end

  # Who paid, for the board. Nil once the person was deleted.
  def label = name

  # Why a member can give its money back.
  def reasons_to_return = Refund::BY_MEMBER

  def paying? = payments.any?(&:under_way?)

  private

  # The one that is under way or a new one, so that no two can succeed. Call it with the row locked.
  def payment_by(way, amount:, due_at:)
    return refuse(:too_many_cards) if payments.any?(&:too_many_cards?)

    payment = payments.under_way.first || payments.new(amount:, accepts: Payment.kinds_for(amount), due_at:, test_data: test_data || StripeGateway.test?)
    return refuse(:payment_ending) if payment.persisted? && payment.ending?
    return refuse(:way_to_pay) unless payment.ways.include?(way)

    mark_as_test if payment.test_data
    payment.update!(way:)
    payment
  end

  # What was paid with invented money is deleted before the site opens.
  def mark_as_test = update!(test_data: true)

  def refuse(reason)
    errors.add :base, reason
    false
  end
end
