module GuestsHelper
  def booking_name(booking) = booking.name || t("gestio.payments.index.forgotten")

  def band_name(band) = t(band, scope: "public.activities.rates")

  # The answer for a child is a no until somebody says yes.
  def photos_in_words(list, attendee)
    return unless attendee.activity.asks?(:photos) || list.no_photos?(attendee)

    t (list.no_photos?(attendee) ? "no" : {true => "yes", nil => "unknown"}[attendee.photos_allowed]), scope: "gestio.guests.photos"
  end

  def payment_of_guest(booking)
    if (payment = booking.last_payment)
      returned = payment.refunded
      [t("gestio.guests.paid", way: t(payment.way, scope: "gestio.payments.ways")), (t("gestio.guests.came", amount: yens(payment.amount)) if payment.left != booking.total), (t("gestio.payments.index.given_back", amount: yens(returned)) if returned.positive?)].compact.join(". ")
    elsif booking.free? then t("gestio.guests.free")
    else
      t("gestio.guests.unpaid", way: t(booking.way_to_pay, scope: "gestio.activities.ways_to_pay"))
    end
  end

  # For the form of a member: what has come, what will, or nothing.
  def way_by_hand_in_words(way)
    return t("gestio.guests.ways.free") if way == Booking::ByHand::FREE

    later = way.start_with?(Booking::ByHand::LATER)
    t(later ? "later" : "paid", scope: "gestio.guests.ways", way: t(way.delete_prefix(Booking::ByHand::LATER), scope: "gestio.activities.ways_to_pay"))
  end
end
