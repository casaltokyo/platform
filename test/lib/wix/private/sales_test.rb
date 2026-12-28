require "test_helper"
require "support/private_lists"
require "support/sample_bookings"

class PrivateSalesTest < ActiveSupport::TestCase
  include PrivateLists
  include SampleBookings

  setup do
    # In the past, because one to come would also have places to count.
    @event = old_event("sopar", "Sopar", starts: "2025-12-06T09:00:00Z", ends: "2025-12-06T12:00:00Z")
    import events: [@event]
  end

  test "a paid order becomes a booking with its people and one payment, although the old site lists it twice" do
    tickets = [old_ticket(guest: "Prova Gran"), old_ticket("Menor 子供 6-17", 2000), old_ticket("Infant 幼児 0-5", 0)]
    counts = sell event_orders: [old_order("A1", "sopar", contact: "ona", tickets:)], payments: [old_payment("pay-A1", 7000)], contacts: [old_contact("ona")]

    booking = there(:order, "A1")
    assert_equal ["confirmed", here("sopar").record, there(:contact, "ona"), %w[adult infant minor], 7000], [booking.state, booking.activity, booking.contact, booking.attendees.map(&:category).sort, booking.total]
    assert_equal [[7000, "old_site", "succeeded", Time.utc(2025, 11, 20, 1, 1)]], booking.payments.map { [it.amount, it.way, it.status, it.received_at] }
    assert_equal [1, 1, 3, 7000], counts.values_at(:bookings, :payments_new, :people, :yen_of_2025)
    assert_not_includes Booking.unpaid, booking
  end

  test "whoever is only in the sales, and tried the site, stays" do
    buyer = Contact.for("A1@example.com", name: "Prova", test_data: true)
    sell event_orders: [old_order("A1", "sopar")], payments: [old_payment("pay-A1")]

    assert_equal buyer, there(:order, "A1").contact
    assert_equal [false, false], [buyer, buyer.identity].map { it.reload.test_data }
  end

  test "with the sign-ups off, a paid order is history and nothing leaves" do
    parts(:sign_ups).switch_off
    assert_nothing_leaves { sell(**everything) }
    assert_equal 1, here("sopar").record.bookings.count
  end

  test "with every part on nothing leaves either" do
    assert Part::KEYS.keys.all? { Part.on? it }
    assert_nothing_leaves { sell(**everything) }
    assert_nothing_leaves { sell(**everything) }
  end

  test "a second import brings nothing new" do
    sell(**everything)
    counts = assert_no_difference(-> { [Contact, Booking, Attendee, PastSale, Payment, Refund, Conversation, Message, Subscription, ImportedRecord].sum(&:count) }) { sell(**everything) }

    assert_empty counts.keys.grep(/new\z/).select { counts[it].positive? }
    assert_equal [2, 14_000], counts.values_at(:orders_same, :yen_of_2025)
  end

  test "a plan and a payment without an order are sales with a name" do
    payments = [old_payment("p1", 9000, order: "wix-plan"), old_payment("p2", 3000, order: {id: "x", description: {items: [{name: "Donació"}], billingAddress: {firstName: "Prova", lastName: "Dona", email: "dona@example.com"}}})]
    sell contacts: [old_contact("ona")], plan_orders: [old_plan("plan", contact: "ona")], payments: payments

    assert_equal ["5 classes", there(:contact, "ona"), 9000], there(:order, "plan").then { [it.title, it.contact, it.payments.sole.amount] }
    assert_equal ["Donació", "dona@example.com", []], there(:sale, "p2").then { [it.title, it.contact.email_address, it.contact.subjects] }
  end

  test "the order of an activity that has no page is a sale with its title" do
    sell event_orders: [old_order("A1", "vell")], payments: [old_payment("pay-A1")], events: [@event, old_event("vell", "Festa vella")]
    assert_equal ["Festa vella", "activity", 5000], there(:order, "A1").then { [it.title, it.kind, it.payments.sole.amount] }
  end

  test "a refund there and one at Square lower the sale, and ask nobody for anything" do
    there_refund = {refunds: [{refundId: "r1", amount: in_yen(1000), status: "SUCCEEDED", createdAt: "2025-11-25T01:00:00Z"}, {refundId: "r2", amount: in_yen(500), status: "FAILED", createdAt: "2025-11-25T01:00:00Z"}]}
    lists = {event_orders: [old_order("A1", "sopar")], payments: [old_payment("pay-A1", status: "PARTIAL_REFUND", **there_refund)]}
    counts = nil
    assert_nothing_leaves { counts = sell(**lists, files: {"refunds.tsv" => "payment\tday\tamount\npay-A1\t26/11/2025\t1.500\n"}) }

    payment = there(:order, "A1").payments.sole
    assert_equal [2500, 2, 4000], [payment.left, counts[:refunds], counts[:yen_of_2025]]
    assert_equal 0, Task.where(kind: "square_refund").count
    assert_no_difference(-> { Refund.count }) { sell(**lists, files: {"refunds.tsv" => "payment\tday\tamount\npay-A1\t26/11/2025\t1.500\n"}) }
  end

  test "a payment that went back whole is worth nothing" do
    assert_equal 0, sell(event_orders: [old_order("A1", "sopar", status: "CANCELED")], payments: [old_payment("pay-A1", status: "REFUND")])[:yen_of_2025]
    assert_equal ["cancelled", 0, 0], there(:order, "A1").then { [it.state, it.payments.sole.left, it.pieces.size] }
  end

  test "what was never paid is counted and left out" do
    orders = [old_order("A1", "sopar", status: "INITIATED"), old_order("A2", "sopar", status: "CANCELED", payment: nil)]
    counts = sell event_orders: orders, payments: [old_payment("pay-A1", status: "DECLINED"), old_payment("x", status: "CANCELED")]

    assert_equal [2, 1, 1, 0], counts.values_at(:orders_out_not_paid, :payments_out_declined, :payments_out_canceled, :payments_new)
    assert_equal 0, Payment.where(way: "old_site").count
  end

  test "a paid order without a payment stops, until somebody has looked at it" do
    lists = {event_orders: [old_order("A1", "sopar")]}
    assert_stops_privately(/\A1 paid orders have no payment.*: A1\z/) { sell(**lists) }

    sell(**lists, files: {"orders_without_payment.txt" => "A1\n"})
    assert_equal ["confirmed", 0], there(:order, "A1").then { [it.state, it.payments.count] }
  end

  test "cash that a member marked there counts once" do
    2.times { assert_equal 5000, sell(event_orders: [old_order("A1", "sopar", method: "offline", payment: nil)])[:yen_of_2025] }
    assert_equal 5000, there(:order, "A1").payments.sole.amount
  end

  test "cash goes back by hand, and is no task for Square" do
    import events: [@event, old_event("caminada", "Caminada", status: "UPCOMING", starts: "2126-01-09T04:00:00Z", ends: "2126-01-09T07:00:00Z")]
    orders = [old_order("A1", "caminada", method: "offline", payment: nil), old_order("A2", "caminada", method: "offline"), old_order("A3", "caminada")]
    sell event_orders: orders, payments: [old_payment("pay-A2"), old_payment("pay-A3", status: "OFFLINE")]

    %w[A1 A2 A3].each do |id|
      booking = there(:order, id)
      assert_equal ["cash", nil], booking.payments.sole.then { [it.way, it.received_by] }
      assert_no_difference(-> { Task.count }) { assert booking.cancel(by: members(:anna), seen: booking.standing) }
      assert_equal [5000, true, nil], booking.payments.sole.refunds.sole.then { [it.owed, it.by_hand?, it.refunded_at] }
    end
  end

  test "cash that went back there already is owed to nobody" do
    lists = {event_orders: [old_order("A1", "sopar", method: "offline")], payments: [old_payment("pay-A1", status: "REFUND")]}
    assert_nothing_leaves { sell(**lists) }
    assert_equal [0, 0, true], there(:order, "A1").payments.sole.then { [it.left, it.refunds.sole.owed, it.refunds.sole.given_back?] }
  end

  test "a ticket that was cancelled there later gives up its place here, once" do
    import events: [@event, old_event("caminada", "Caminada", status: "UPCOMING", starts: "2126-01-09T04:00:00Z", ends: "2126-01-09T07:00:00Z")]
    tickets = [old_ticket(guest: "Prova Gran"), old_ticket(guest: "Prova Segona"), old_ticket(guest: "Prova Tercera"), old_ticket("Menor 子供 6-17", 2000)]
    lists = ->(*gone) { {event_orders: [old_order("A1", "caminada", tickets: tickets.map.with_index { |ticket, n| gone.include?(n) ? ticket.merge("canceled" => true) : ticket })], payments: [old_payment("pay-A1", 17_000)]} }
    coming = -> { there(:order, "A1").attendees.reject(&:cancelled_at).map(&:name).compact.sort }
    sell(**lists.call)

    2.times { sell(**lists.call(1)) }
    assert_equal ["Prova Gran", "Prova Tercera"], coming.call
    assert_equal 3, Attendee.taking_places_in(here("caminada").record).count
    sell(**lists.call(0, 1))
    assert_equal ["Prova Tercera"], coming.call
    assert_predicate there(:order, "A1"), :confirmed?

    assert_nothing_leaves { sell(**lists.call(0, 1, 2, 3)) }
    assert_equal "cancelled", there(:order, "A1").state
  end

  test "the totals that somebody wrote have to be right" do
    lists = {event_orders: [old_order("A1", "sopar")], payments: [old_payment("pay-A1"), old_payment("late", 300, at: "2025-12-30T01:00:00Z"), old_payment("before", 70, at: "2024-12-30T01:00:00Z")]}
    assert_stops_privately(/\AUp to 2025-12-26 the payments add up to 5000, and totals.tsv says 5001\z/) { sell(**lists, files: {"totals.tsv" => "day\tamount\n26/12/2025\t5.001\n"}) }
    assert_equal 5300, sell(**lists, files: {"totals.tsv" => "day\tamount\n26/12/2025\t5.000\n"})[:yen_of_2025]
  end

  test "who booked for an activity that was cancelled gets nothing back now" do
    import events: [@event, old_event("anul", "Anul·lada", status: "CANCELED")]
    sell event_orders: [old_order("A1", "anul")], payments: [old_payment("pay-A1")]

    assert_equal "cancelled", there(:order, "A1").state
    assert_equal [5000, 0], [there(:order, "A1").payments.sole.left, Refund.count]
  end

  test "places that were sold there for an activity to come are taken here" do
    import events: [@event, old_event("caminada", "Caminada", status: "UPCOMING", starts: "2126-01-09T04:00:00Z", ends: "2126-01-09T07:00:00Z")]
    activity = here("caminada").record
    activity.update! places: 1, sign_up_closes_at: Time.utc(2126, 1, 8)
    order = old_order("A1", "caminada", at: 1.week.ago.iso8601)
    assert_no_difference(-> { BoardNotice.count }) { sell event_orders: [order], payments: [old_payment("pay-A1", at: 1.week.ago.iso8601)] }
    assert_equal ["none", true], activity.reload.then { [it.availability, it.told_full_at.present?] }
    assert_equal({"adult" => 1}, Attendee.taking_places_in(activity).group(:category).count)

    sell event_orders: [order.merge("status" => "CANCELED")], payments: [old_payment("pay-A1", at: 1.week.ago.iso8601)]
    assert_empty Attendee.taking_places_in(activity)
  end

  test "an order without a payment that was cancelled there later is cancelled here" do
    import events: [@event, old_event("caminada", "Caminada", status: "UPCOMING", starts: "2126-01-09T04:00:00Z", ends: "2126-01-09T07:00:00Z")]
    orders = [old_order("free", "caminada", tickets: [old_ticket("Adult 大人", 0)], payment: nil), old_order("cash", "caminada", method: "offline", payment: nil)]
    sell event_orders: orders
    assert_equal 2, Attendee.taking_places_in(here("caminada").record).count

    counts = sell event_orders: orders.map { it.merge("status" => "CANCELED") }
    assert_equal [%w[cancelled cancelled], 0, 2], [%w[free cash].map { there(:order, it).state }, Attendee.taking_places_in(here("caminada").record).count, counts[:orders_same]]
    # Whether the cash went back is for a member to say.
    assert_equal 5000, there(:order, "cash").payments.sole.left
  end

  test "a part that went back there may have been for a place, so a member decides when somebody cancels here" do
    import events: [@event, old_event("caminada", "Caminada", status: "UPCOMING", starts: "2126-01-09T04:00:00Z", ends: "2126-01-09T07:00:00Z")]
    back = {refunds: [{refundId: "r1", amount: in_yen(5000), status: "SUCCEEDED", createdAt: "2025-11-25T01:00:00Z"}]}
    sell event_orders: [old_order("A1", "caminada", tickets: [old_ticket, old_ticket])], payments: [old_payment("pay-A1", 10_000, status: "PARTIAL_REFUND", **back)]

    booking = there(:order, "A1")
    assert booking.take_out(booking.attendees.first)
    assert_equal [5000, 5000], [booking.payments.sole.refunded, booking.refund_requests.sole.amount]
  end

  test "somebody whose ticket says no age is looked for in the photos" do
    counts = sell event_orders: [old_order("A1", "sopar", tickets: [old_ticket("Entrada general", guest: "Prova Gran"), old_ticket(guest: "Prova Major")])], payments: [old_payment("pay-A1", 10_000)]

    photo = Photo.new(created_at: here("sopar").record.ends_at + 1.hour)
    assert_equal [["Prova Gran"], 1], [here("sopar").record.photo_refusals(photo).map { it.record.name }, counts[:tickets_without_age]]
  end

  test "an order of the shop is a sale with the names of what was bought" do
    orders = [old_shop_order("s1", "Samarreta", "Bossa", contact: "ona"), old_shop_order("s2", "Llibre", status: "NOT_PAID")]
    counts = nil
    2.times { counts = sell contacts: [old_contact("ona")], shop_orders: orders, payments: [old_payment("p1", 3000, order: "s1")] }

    assert_equal ["Samarreta, Bossa", "shop", there(:contact, "ona"), 3000], there(:order, "s1").then { [it.title, it.kind, it.contact, it.payments.sole.amount] }
    assert_equal [1, 1, 3000], counts.values_at(:orders_same, :orders_out_not_paid, :yen_of_2025)
  end

  test "a sale that was deleted here does not come back, and one without a page or money is left out" do
    lists = {event_orders: [old_order("gratis", "vell", tickets: [old_ticket("Adult 大人", 0)], payment: nil)], plan_orders: [old_plan("plan")], payments: [old_payment("p1", 9000, order: "wix-plan")], events: [@event, old_event("vell", "Festa vella")]}
    assert_equal 1, sell(**lists)[:orders_out_without_page_or_money]
    there(:order, "plan").tap { |sale| sale.payments.sole.delete }.destroy!

    counts = assert_no_difference(-> { PastSale.count + Payment.count }) { sell(**lists) }
    assert_equal [1, 9000], counts.values_at(:orders_deleted_here, :yen_of_2025)
  end

  test "a part that went back without an amount stops" do
    assert_stops_privately(/given back in part and the list does not say how much/) { sell event_orders: [old_order("A1", "sopar")], payments: [old_payment("pay-A1", status: "PARTIAL_REFUND")] }
  end

  test "a line that somebody writes above another in the refunds repeats none" do
    lists = {event_orders: [old_order("A1", "sopar")], payments: [old_payment("pay-A1")]}
    file = ->(*lines) { {"refunds.tsv" => "payment\tday\tamount\n#{lines.map { "pay-A1\t#{it}\n" }.join}"} }
    sell(**lists, files: file.call("26/11/2025\t500", "26/11/2025\t500"))
    sell(**lists, files: file.call("20/11/2025\t100", "26/11/2025\t500", "26/11/2025\t500"))

    assert_equal [100, 500, 500], there(:order, "A1").payments.sole.refunds.map(&:amount).sort
  end

  test "a place that an import frees shows in the page, and is offered to nobody by mail" do
    activity = activities(:chestnuts)
    ImportedRecord.create! source: "wix", outside_id: "chestnuts", record: activity, language: "ca"
    activity.update! places: 1
    lists = {event_orders: [old_order("A1", "chestnuts", at: 1.day.ago.iso8601)], payments: [old_payment("pay-A1", at: 1.day.ago.iso8601)]}
    sell(**lists)
    assert_equal "none", activity.reload.availability
    line = waiting(activity:)

    assert_nothing_leaves { sell(**lists, event_orders: [lists[:event_orders].first.merge("status" => "CANCELED")]) }
    assert_equal %w[few waiting], [activity.reload.availability, line.reload.state]
  end

  test "an order of somebody who was deleted here keeps the money and no name" do
    lists = {contacts: [old_contact("ona")], event_orders: [old_order("A1", "sopar", contact: "ona", tickets: [old_ticket(guest: "Prova Gran")])], payments: [old_payment("pay-A1")]}
    import_private contacts: lists[:contacts]
    there(:contact, "ona").destroy!
    sell(**lists)

    assert_equal [nil, nil, nil, [nil], 5000], there(:order, "A1").then { [it.contact, it.name, it.email_address, it.attendees.map(&:name), it.payments.sole.amount] }
  end

  test "nor does an order give back the other address or another contact of somebody who was deleted here" do
    import_private contacts: [old_contact("ona"), old_contact("pau")]
    there(:contact, "ona").destroy!
    again = old_contact("nova", email: "ona@example.com", others: ["segona@example.com", "pau@example.com"])
    orders = [old_order("A1", "sopar", contact: "nova", email: "tercera@example.com"), old_order("A2", "sopar", email: "segona@example.com"), old_order("A3", "sopar", email: "pau@example.com")]
    sell contacts: [old_contact("ona"), again, old_contact("pau")], event_orders: orders, payments: %w[A1 A2 A3].map { old_payment("pay-#{it}") }

    assert_equal [nil, nil, there(:contact, "pau")], %w[A1 A2 A3].map { there(:order, it).contact }
    assert_equal [nil, nil], there(:order, "A1").then { [it.name, it.email_address] }
    assert_not Identity.exists?(email_address: %w[segona@example.com tercera@example.com])
  end

  test "whoever comes later is not taken for somebody who was deleted here, because of an address in the list of another" do
    import_private contacts: [old_contact("ona")]
    there(:contact, "ona").destroy!
    again = old_contact("nova", email: "ona@example.com", others: ["pau@example.com"])
    import_private contacts: [old_contact("ona"), again, old_contact("pau")]
    assert_equal ["pau@example.com"], there(:contact, "pau").identities.map(&:email_address)
  end

  test "it stops at another currency, at a part of a yen and before the texts" do
    assert_stops_privately(/not in yen/) { sell payments: [old_payment("x").merge("amount" => {"amount" => "5", "currency" => "EUR"})] }
    assert_stops_privately(/not in whole yen/) { sell payments: [old_payment("x", "5.5")] }
    assert_stops_privately(/refunds.tsv has 1 payments that are not in the list/) { sell files: {"refunds.tsv" => "payment\tday\tamount\nno\t26/11/2025\t1\n"} }
    ImportedRecord.where(record_type: "Activity").delete_all
    assert_stops_privately(/Bring the texts of the old site first/) { sell event_orders: [old_order("A1", "sopar")], payments: [old_payment("pay-A1")] }
  end

  private

  def everything
    {contacts: [old_contact("ona"), old_contact("pau", state: "UNSUBSCRIBED")], event_orders: [old_order("A1", "sopar", contact: "ona")], plan_orders: [old_plan("plan", contact: "pau")],
     payments: [old_payment("pay-A1"), old_payment("p1", 9000, order: "wix-plan")], submissions: [old_message("m1", seen: false), old_message("m2")]}
  end

  def sell(events: Fake::WixGateway.old_events, **)
    Fake::WixGateway.old_events = events
    import_private(**)
  end
end
