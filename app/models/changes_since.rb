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

  # Also what went back. A row counts by when it was last written, and not by the day of the money: that one is typed by a
  # member or told by Stripe, and is cleared when a refund is undone. So one that is tried again is here too.
  def payments
    received = Payment.money_succeeded.or(Payment.money_cancelled.where(way: Payment::BY_HAND)).where(updated_at: since).to_a
    # One without its payment is years old.
    returned = Refund.where(updated_at: since).where.not(payment: nil).includes(:payment).to_a
    Payable.load_for received + returned.map(&:payment)
    in_order [*received, *returned].map { row it, it.updated_at }
  end

  # The bookings that somebody finished, the list of those who wait with what became of each offer, and what was given
  # up of any of them. A form that nobody finished was neither confirmed nor in the list.
  def sign_ups
    taken_out = [Attendee, Booking::Product].map { Booking.where(id: it.where(cancelled_at: since).select(:booking_id)) }
    changed = [Booking.where(updated_at: since), *taken_out].reduce(:or)
    finished = changed.and(Booking.where.not(confirmed_at: nil).or(Booking.where.not(waiting_since: nil)))
    in_order finished.includes(:attendees, products: :rate, activity: :current_editions, payments: :refunds)
      .map { |booking| row booking, booking.updated_at, *[*booking.attendees, *booking.products].map(&:cancelled_at) }
  end

  # Who left the newsletter, or one subject of it.
  def departures = in_order(Subscription.where(left_at: since).includes(contact: %i[identity subscriptions]).map { row it, it.left_at })

  private

  def since = (@moment..)

  def in_order(rows) = rows.sort_by { [it.at, it.record.id] }
  def row(record, *times) = Row.new(at: times.compact.max, record:)
end
