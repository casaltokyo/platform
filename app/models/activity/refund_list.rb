# Whoever paid for an activity that the Casal has cancelled, and what each one gets back. Nothing leaves until a member
# has read the list and confirms it, but for a course that is called off (see Activity::Course).
class Activity::RefundList
  attr_reader :activity, :bookings

  # Those that still have money to give back.
  def self.waiting
    Activity.where.not(cancelled_at: nil).where(id: Booking.confirmed.select(:activity_id)).includes(:current_editions).order(:starts_at, :id).map { new(it) }.select(&:any?)
  end

  def initialize(activity)
    @activity = activity
    confirmed = activity.cancelled? ? activity.bookings.confirmed.includes(:attendees, :products, payments: :refunds).order(:id) : []
    @bookings = confirmed.select { it.owed_for_cancelled.positive? }
  end

  def any? = bookings.any?
  def total = bookings.sum(&:owed_for_cancelled)
  def by_hand = bookings.select { it.last_payment.then { |payment| payment.by_hand? || payment.at_square? } }.sum(&:owed_for_cancelled)
  def online = total - by_hand

  # What has to be added at Stripe, so that all of them leave. It asks Stripe.
  def missing_at_stripe = online.zero? ? 0 : [online - StripeGateway.current(part: nil).available, 0].max

  # What the member has read.
  def mark = Digest::SHA256.hexdigest(bookings.map { "#{it.id}:#{it.last_payment.id}:#{it.owed_for_cancelled}" }.join(" "))

  def give_back_all(by:) = bookings.each { it.give_back_all(by:) }

  # False when somebody else paid, cancelled or got money back since the list was read.
  def confirm(by:, seen:)
    activity.with_lock do
      now = self.class.new(activity)
      now.any? && now.mark == seen && now.give_back_all(by:).any?
    end
  end
end
