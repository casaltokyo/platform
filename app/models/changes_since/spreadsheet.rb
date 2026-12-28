# One of the three lists as a file for Excel and Google Sheets.
class ChangesSince::Spreadsheet
  delegate :l, :name_of_guest, :payment_of_guest, :pieces_in_words, :record_name, :t, to: "ApplicationController.helpers", private: true

  COLUMNS = {
    "payments" => %i[at kind state amount way what name email_address stripe],
    "sign_ups" => %i[at state activity day name email_address phone language people products total payment],
    "departures" => %i[at email_address name subject why now]
  }

  def initialize(list, rows)
    @list = list
    @rows = rows
  end

  def to_s = SpreadsheetFile.write(name: t(@list, scope: "gestio.changes_exports.lists"), header:, rows:)

  def header = COLUMNS.fetch(@list).map { t(it, scope: "gestio.changes_exports.columns") }

  def rows
    @rows.map do |row|
      cells = {at: l(row.at)}.merge(send(:"of_#{@list}", row.record))
      COLUMNS.fetch(@list).map { cells.fetch it }
    end
  end

  private

  def of_payments(record)
    return of_refund(record) if record.is_a?(Refund)

    of_payment(record, kind: "payment", amount: record.amount, state: record.money_succeeded? ? "done" : "undone", stripe: record.stripe_id)
  end

  def of_refund(refund)
    of_payment(refund.payment, kind: "refund", amount: -refund.amount, state: refund.refunded_at ? "done" : "pending", stripe: refund.stripe_id)
  end

  def of_payment(payment, kind:, state:, **)
    payable = payment.payable
    payer = payable.payer_details
    {kind: word("kinds", kind), state: word("states", state), way: t(payment.way, scope: "gestio.payments.ways"), what: payable.name_for_board, name: payer[:name] || payment.person, email_address: payer[:email_address] || payment.email_address, **}
  end

  def of_sign_ups(booking)
    people, products = [booking.attendees, booking.products].map { |pieces| pieces.reject(&:cancelled_at) }
    {state: word("states", booking.state), activity: record_name(booking.activity), day: booking.activity.starts_at&.then { l it }, name: booking.name, email_address: booking.email_address, phone: booking.phone,
     language: t(booking.language, scope: "public.languages"), people: people.map { [name_of_guest(it), it.age].compact.join(", ") }.join("; ").presence, products: pieces_in_words(products).join(", ").presence,
     total: booking.total, payment: (payment_of_guest(booking) if booking.confirmed? || booking.last_payment)}
  end

  # A contact that was deleted has left its address. Whoever came back must not be taken off the list of the old site, but an address that was changed must.
  def of_departures(subscription)
    contact = subscription.contact
    again = contact&.subscriptions&.any? { it.current? && it.subject == subscription.subject }
    now = if !again then word("now", "gone")
    elsif contact.email_address == subscription.left_address then word("now", "back")
    else t("gestio.changes_exports.now.elsewhere", address: contact.email_address)
    end
    {email_address: subscription.left_address, name: contact&.name, subject: Subscription.name_of(subscription.subject, locale: :ca), why: word("departures", subscription.left_because), now:}
  end

  def word(kind, name) = t(name, scope: "gestio.changes_exports.#{kind}")
end
