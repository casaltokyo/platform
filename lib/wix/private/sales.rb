# What was sold in the old site, each sale once. The money comes from its list of payments. The orders say what it was
# for and who comes, and an order that was paid and has no payment stops the import, because counting it by itself
# could count it twice.
class Wix::Private::Sales < Wix::Private::Step
  SOLD = %w[APPROVED OFFLINE PARTIAL_REFUND REFUND]
  COMING = %w[FREE PAID PARTIALLY_PAID]
  # From the youngest: "Infant 幼児 0-5", "Menor 子供 6-17", "Adult 大人".
  AGES = {"infant" => /infant|幼児|\b0-5\b/i, "minor" => /menor|子供|\b6-17\b/i, "adult" => /adult|大人/i}
  # Cash that a member marked there. Such an order can have no payment.
  BY_HAND = /\Aoffline\z/i
  CASH = "cash"

  # keys are the names under which a payment can know it.
  Order = Data.define(:kind, :id, :keys, :event_id, :contact_id, :email, :name, :title, :at, :paid, :by_hand, :total, :cancelled, :tickets)

  def bring(event_orders:, plan_orders:, shop_orders:, payments:, events:, folder:, people:)
    @people, @events = people, events.to_h { [it.fetch("id"), it.fetch("title")] }
    @refunds = folder.refunds
    @activities = ImportedRecord.wix.of_texts.where(record_type: "Activity").includes(:record).index_by(&:outside_id)
    raise Stopped, "Bring the texts of the old site first: the orders belong to its activities" if event_orders.any? && @activities.empty?

    @orders = [*all(event_orders, "Order of an activity", :event_order), *all(plan_orders, "Order of a plan", :plan_order), *all(shop_orders, "Order of the shop", :shop_order)]
    by_key = @orders.each_with_object({}) { |order, all| order.keys.each { all[it] = order } }
    @paid, @received, @to_come = Hash.new { |all, order| all[order] = [] }, Hash.new(0), Set.new

    alone = []
    each_numbered(payments, "Payment") do |payment, _|
      next unless sold?(payment)

      order = keys_of(payment).filter_map { by_key[it] }.first
      order ? @paid[order] << payment : alone << payment
    end
    stop_without_payment folder.orders_without_payment
    stop_with_unknown_refunds payments

    each_numbered(@orders, "Order, all lists together,") { |order| bring_order order }
    each_numbered(alone, "Payment without an order") { |payment| bring_alone payment }
    compare folder.totals
    @received.sort.each { |day, amount| @counts[:"yen_of_#{day.year}"] += amount }
    # Not follow_bookings, which offers a free place by mail.
    @to_come.each(&:note_availability)
  end

  private

  def all(items, name, reader)
    [].tap { |orders| each_numbered(items, name) { |item| orders << send(reader, item) } }
  end

  def event_order(order)
    status, total = order.fetch("status"), yen(order["totalPrice"] || {"amount" => "0"})
    Order.new(kind: "activity", id: order.fetch("orderNumber"), keys: [order.fetch("orderNumber"), order.dig("paymentDetails", "transaction", "transactionId")].compact,
      event_id: order.fetch("eventId"), contact_id: order["contactId"], email: email_in(order["email"]), name: full_name(order["firstName"], order["lastName"]),
      title: @events[order.fetch("eventId")] || "Activitat de la web antiga", at: Time.zone.parse(order.fetch("created")), paid: status.in?(COMING), by_hand: order["method"].to_s.match?(BY_HAND),
      total:, cancelled: status == "CANCELED", tickets: order["tickets"].to_a)
  end

  def plan_order(order)
    Order.new(kind: "plan", id: order.fetch("id"), keys: [order.fetch("id"), order["wixPayOrderId"]].compact_blank, event_id: nil, contact_id: order.dig("buyer", "contactId"), email: nil, name: nil,
      title: order.fetch("planName"), at: Time.zone.parse(order.fetch("createdDate")), paid: order["lastPaymentStatus"] == "PAID", by_hand: order["type"].to_s.match?(BY_HAND),
      total: whole_yen(order.fetch("planPrice")), cancelled: order["status"] == "CANCELED", tickets: [])
  end

  def shop_order(order)
    buyer = order.fetch("buyerInfo", {})
    Order.new(kind: "shop", id: order.fetch("id"), keys: [order.fetch("id")], event_id: nil, contact_id: buyer["contactId"], email: email_in(buyer["email"]),
      name: full_name(*order.dig("billingInfo", "contactDetails").to_h.values_at("firstName", "lastName")), title: order.fetch("lineItems").map { it.dig("productName", "original") }.join(", "),
      at: Time.zone.parse(order.fetch("createdDate")), paid: order["paymentStatus"].in?(%w[PAID PARTIALLY_REFUNDED FULLY_REFUNDED]), by_hand: false,
      total: whole_yen(order.dig("priceSummary", "total", "amount")), cancelled: order["status"] == "CANCELED", tickets: [])
  end

  def sold?(payment)
    status = payment.fetch("status")
    return true if status.in?(SOLD)

    @counts[:"payments_out_#{status.downcase}"] += 1
    false
  end

  def keys_of(payment) = [payment.fetch("transactionId"), *payment.fetch("order", {}).values_at("id", "wixAppOrderId")].compact_blank

  def stop_without_payment(looked_at)
    without = @orders.select { it.paid && it.total.positive? && !it.by_hand && !@paid.key?(it) }
    explained, open = without.partition { looked_at.include? it.id }
    raise Stopped, "#{open.size} paid orders have no payment. Look at them there, and write in orders_without_payment.txt those that are right: #{open.map(&:id).join(", ")}" if open.any?

    @counts[:orders_without_payment] = explained.size if explained.any?
  end

  def stop_with_unknown_refunds(payments)
    unknown = @refunds.pluck(:payment).uniq - payments.select { it["status"].in? SOLD }.pluck("transactionId")
    raise Stopped, "refunds.tsv has #{unknown.size} payments that are not in the list" if unknown.any?
  end

  def bring_order(order)
    payments = @paid.fetch(order, [])
    known = row(:order, order.id)
    return bring_again(order, known, payments) if known
    return @counts[:orders_out_not_paid] += 1 unless payments.any? || order.paid

    activity = @activities[order.event_id]&.record
    # No money, and no page to show who came.
    return @counts[:orders_out_without_page_or_money] += 1 if activity.nil? && payments.empty? && !order.by_hand

    addresses = [order.email].compact
    contact = @people.find(id: order.contact_id, addresses:, name: order.name)
    record = activity ? booking(order, activity, contact, gone: @people.gone?(id: order.contact_id, addresses:)) : PastSale.create!(contact:, kind: order.kind, title: order.title, sold_at: order.at, created_at: order.at, test_data: @test_data)
    keep :order, order.id, record
    @counts[activity ? :bookings : :other_sales] += 1
    pay(order, record, payments)
  end

  def bring_again(order, known, payments)
    if known.deleted?
      count_money order, payments
      return @counts[:orders_deleted_here] += 1
    end
    if known.record.is_a?(Booking) && known.record.confirmed?
      order.cancelled ? cancel(known.record, Time.current) : cancel_tickets(order, known.record)
    end
    @counts[:orders_same] += 1
    pay(order, known.record, payments)
  end

  def bring_alone(payment)
    id = payment.fetch("transactionId")
    known = row(:sale, id)
    if known&.deleted?
      count_money nil, [payment]
      return @counts[:orders_deleted_here] += 1
    end
    record = known&.record || past_sale(payment).tap { keep :sale, id, it }
    @counts[known ? :orders_same : :other_sales] += 1
    pay(nil, record, [payment])
  end

  def past_sale(payment)
    description = payment.dig("order", "description").to_h
    address = description["billingAddress"].to_h
    contact = @people.find(addresses: [email_in(address["email"])].compact, name: full_name(*address.values_at("firstName", "lastName")))
    at = Time.zone.parse(payment.fetch("createdAt"))
    PastSale.create!(contact:, kind: "shop", title: description["items"].to_a.filter_map { it["name"].presence }.join(", ").presence || "Venda de la web antiga", sold_at: at, created_at: at, test_data: @test_data)
  end

  # Nobody is told anything: the messages of a booking come from its own methods, which are not called here.
  def booking(order, activity, contact, gone:)
    pieces = order.tickets.map { attendee(it, order, gone:) }
    # Whoever had a place in an activity that did not take place gets nothing back now: that was settled there.
    ended = activity.cancelled_at || (order.at if order.cancelled)
    pieces.each { it.cancelled_at ||= ended }
    booking = Booking.create!(activity:, contact:, state: ended ? "cancelled" : "confirmed", name: (order.name || contact&.name unless gone), email_address: (order.email || contact&.email_address unless gone),
      language: contact&.language || "ca", way_to_pay: ((order.by_hand ? CASH : Activity::Places::ONLINE) if order.total.positive?), confirmed_at: order.at, cancelled_at: ended, created_at: order.at, attendees: pieces)
    @to_come << activity unless activity.finished?
    booking
  end

  def attendee(ticket, order, gone:)
    age = age_of(ticket)
    @counts[:tickets_without_age] += 1 unless age
    @counts[:people] += 1
    # Of whom the ticket does not say the age, it can be a child, so there is no yes to the photos.
    Attendee.new(category: age || "adult", photos_allowed: (false unless age), name: (guest_of(ticket) unless gone), amount: price_of(ticket), cancelled_at: (order.at if ticket["canceled"]), created_at: order.at)
  end

  def age_of(ticket) = AGES.find { |_, words| ticket.fetch("name").match? words }&.first
  def guest_of(ticket) = ticket["guestFullName"].to_s.squish.presence
  def price_of(ticket) = ticket["free"] ? 0 : yen(ticket["price"] || {"amount" => "0"})

  # Nothing says which ticket somebody here is, so what counts is how many of one age and price are cancelled there and
  # not yet here. Those with the name of such a ticket come first.
  def cancel_tickets(order, booking)
    gone = order.tickets.select { it["canceled"] }.group_by { [age_of(it) || "adult", price_of(it)] }.flat_map do |kind, tickets|
      cancelled, coming = booking.attendees.select { [it.category, it.amount] == kind }.partition(&:cancelled_at)
      names = tickets.map { guest_of it } - cancelled.map(&:name)
      coming.sort_by { [names.include?(it.name) ? 0 : 1, it.id] }.first([tickets.size - cancelled.size, 0].max)
    end
    return if gone.empty?
    return cancel(booking, Time.current) if (booking.attendees.reject(&:cancelled_at) - gone).empty?

    booking.attendees.where(id: gone).update_all cancelled_at: Time.current, updated_at: Time.current
    @to_come << booking.activity unless booking.activity.finished?
  end

  def cancel(booking, at)
    booking.attendees.where(cancelled_at: nil).update_all cancelled_at: at, updated_at: at
    booking.update! state: "cancelled", cancelled_at: at
    @to_come << booking.activity unless booking.activity.finished?
  end

  def pay(order, record, payments)
    count_money order, payments
    payments.each { |payment| bring_payment payment, record, in_cash: order&.by_hand || payment["status"] == "OFFLINE" }
    return unless payments.empty? && order&.by_hand && order.total.positive? && !row(:payment_of_order, order.id)

    keep :payment_of_order, order.id, payment_for(record, amount: order.total, at: order.at, in_cash: true)
  end

  def bring_payment(payment, record, in_cash:)
    id = payment.fetch("transactionId")
    known = row(:payment, id) || keep(:payment, id, payment_for(record, amount: yen(payment.fetch("amount")), at: Time.zone.parse(payment.fetch("createdAt")), in_cash:))
    refunds_of(payment).each do |key, amount, at|
      next if row(:refund, key)

      # The money is on its way already, so there is neither a task nor a mail.
      keep :refund, key, known.record.refunds.create!(amount:, reason: "old_site", state: "done", refunded_at: at, created_at: at, test_data: @test_data)
      @counts[:refunds] += 1
    end
  end

  def payment_for(record, amount:, at:, in_cash:)
    @counts[:payments_new] += 1
    Payment.create!(payable: record, amount:, accepts: [], way: in_cash ? CASH : Payment::OLD_SITE, status: "succeeded", state: "done", received_at: at, created_at: at, test_data: @test_data)
  end

  # Those that the old site knows, and those that were made at Square, which somebody has written in the folder.
  def refunds_of(payment) = refunds_there(payment) + refunds_at_square(payment)

  def refunds_there(payment)
    done = payment["refunds"].to_a.select { it["status"] == "SUCCEEDED" }.map { [it.fetch("refundId"), yen(it.fetch("amount")), Time.zone.parse(it.fetch("createdAt"))] }
    return done if done.any? || payment["status"].in?(%w[APPROVED OFFLINE])
    raise Stopped, "A payment was given back in part and the list does not say how much" unless payment["status"] == "REFUND"

    [["all of #{payment.fetch("transactionId")}", yen(payment.fetch("amount")), Time.zone.parse(payment["updatedAt"] || payment.fetch("createdAt"))]]
  end

  def refunds_at_square(payment)
    id = payment.fetch("transactionId")
    @refunds.select { it[:payment] == id }.group_by { [it[:day], it[:amount]] }.flat_map do |(day, amount), equal|
      # By what the line says, because somebody can write another one above it.
      equal.each_index.map { |number| ["square #{id} #{day.iso8601} #{amount} #{number}", amount, day.in_time_zone] }
    end
  end

  def count_money(order, payments)
    received = payments.map { [yen(it.fetch("amount")) - refunds_there(it).sum(&:second), Time.zone.parse(it.fetch("createdAt"))] }
    received << [order.total, order.at] if payments.empty? && order&.by_hand
    received.each { |amount, at| @received[at.to_date] += amount }
  end

  # What the pages of the old site add up to, up to a day of a year.
  def compare(expected)
    expected.each do |day, amount|
      ours = @received.sum { |date, amount_then| date.between?(day.beginning_of_year, day) ? amount_then : 0 }
      raise Stopped, "Up to #{day} the payments add up to #{ours}, and totals.tsv says #{amount}" unless ours == amount
    end
  end

  def yen(money)
    raise Stopped, "There is an amount that is not in yen" unless [money["currency"], "JPY"].compact.uniq == %w[JPY]
    whole_yen money.fetch("amount")
  end

  def whole_yen(amount)
    BigDecimal(amount.to_s).then { it.frac.zero? ? it.to_i : raise(Stopped, "There is an amount that is not in whole yen") }
  end
end
