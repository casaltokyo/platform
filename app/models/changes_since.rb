# What happened on the site since a moment, for going back to the old one: it knows nothing of what was paid, booked or
# left here. Three lists, each in the order in which it happened.
class ChangesSince
  LISTS = %w[payments sign_ups departures]

  # at is the last time since that moment.
  Row = Data.define(:at, :record)

  def initialize(moment)
    @moment = moment
  end

  def list(name) = public_send(LISTS.fetch(LISTS.index(name)))

  # Also what went back. Cash and transfers get the day that a member typed, which can be before the moment when it was
  # noted down after it.
  def payments
    received = Payment.money_succeeded.where(received_at: since).or(Payment.money_succeeded.where(way: Payment::BY_HAND, created_at: since))
    # One without its payment is years old.
    returned = Refund.where(created_at: since).or(Refund.where(refunded_at: since)).or(Refund.where(by_hand: true, updated_at: since).where.not(refunded_at: nil))
    received, returned = received.to_a, returned.where.not(payment: nil).includes(:payment).to_a
    Payable.load_for received + returned.map(&:payment)
    in_order received.map { row it, it.received_at, (it.created_at if it.by_hand?) } +
      returned.map { row it, it.created_at, it.refunded_at, (it.updated_at if it.by_hand? && it.refunded_at) }
  end

  # The bookings that somebody finished, the list of those who wait, and what was given up of any of them. Whoever
  # accepts an offer of the list is held again until the last step. A form that nobody finished has no time.
  def sign_ups
    taken_out = [Attendee, Booking::Product].map { it.where(cancelled_at: since).select(:booking_id) }
    times = %i[confirmed_at waiting_since cancelled_at].map { Booking.where(it => since) }
    changed = [*times, *taken_out.map { Booking.where(id: it) }].reduce(:or)
    finished = changed.where.not(state: "lapsed").and(Booking.where.not(confirmed_at: nil).or(Booking.where.not(waiting_since: nil)))
    in_order finished.includes(:attendees, products: :rate, activity: :current_editions, payments: :refunds)
      .map { |booking| row booking, booking.confirmed_at, booking.waiting_since, booking.cancelled_at, *[*booking.attendees, *booking.products].map(&:cancelled_at) }
  end

  # Who left the newsletter, or one subject of it.
  def departures = in_order(Subscription.where(left_at: since).includes(contact: %i[identity subscriptions]).map { row it, it.left_at })

  private

  def since = (@moment..)

  def in_order(rows) = rows.sort_by { [it.at, it.record.id] }
  def row(record, *times) = Row.new(at: times.compact.select { since.cover? it }.max, record:)
end
