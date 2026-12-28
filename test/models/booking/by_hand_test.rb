require "test_helper"
require "support/paying"
require "support/query_count"
require "support/sample_bookings"

class Booking::ByHandTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include Paying
  include QueryCount
  include SampleBookings

  setup do
    LegalText.write_missing
    @anna = members(:anna)
    @activity = activities(:chestnuts)
    @activity.update! pay_later: %w[cash transfer]
  end

  test "somebody who has paid with Square has a place, and the money counts as income of the activity" do
    booking = by_hand(adults: 2, way: "square")
    assert_equal ["confirmed", 6000, @anna], [booking.state, booking.total, booking.added_by]
    assert_equal ["square", 6000, @anna], booking.last_payment.then { [it.way, it.amount, it.received_by] }
    assert_not booking.unpaid?

    income = Activity::Income.new(@activity)
    assert_equal [6000, 6000, {"square" => 6000}], [income.of_sign_ups, income.total, income.by_way]
    assert_equal 23, Activity::Capacity.of(@activity).places_left
  end

  test "somebody who will pay owes it, and somebody who does not have to pay owes nothing" do
    assert_equal ["transfer", 3000, true], by_hand(way: "later_transfer").then { [it.way_to_pay, it.total, it.unpaid?] }
    assert_equal [nil, 0, false], by_hand(way: "free").then { [it.way_to_pay, it.total, it.unpaid?] }
    assert_equal 0, Activity::Income.new(@activity).total
  end

  test "nobody who is added by hand has a consent, and an answer that allows photos is not kept" do
    @activity.update! asks: %w[photos]
    people = [{category: "adult", name: "U Inventat", photos_allowed: true}, {category: "adult", name: "Dos Inventat", photos_allowed: false}, {category: "adult"}]
    booking = assert_no_difference("Consent.count") { by_hand(people:) }

    assert_equal [nil, false, nil], booking.attendees.order(:id).map(&:photos_allowed)
    child = by_hand(people: [{category: "minor", name: "Tres Inventat", photos_allowed: true}])
    assert_equal [false], child.attendees.map(&:photos_allowed)
    assert_equal ["Dos Inventat"], PhotoRefusal.where(contact: booking.contact).map(&:name)
    assert_not booking.agreed_to_mail
  end

  test "somebody without an address gets no mail, and is a contact" do
    booking = by_hand(email_address: "")
    assert_equal ["Persona Prova", nil], [booking.contact.name, booking.contact.email_address]
    carry_out_all
    assert_empty mails

    by_hand(email_address: "nora@example.com")
    carry_out_all
    assert_equal ["nora@example.com"], mails.flat_map(&:to)
  end

  test "there are never more than there are places, and whoever waits comes first" do
    @activity.update! places: 1
    taken = by_hand
    first = waiting
    assert_not by_hand_or_not(booking)

    taken.cancel
    assert_equal "offered", first.reload.state
    refused = booking
    assert_not by_hand_or_not(refused)
    assert_equal %i[no_places], reasons(refused)
    assert_equal "No queden prou places. Si vols que hi càpiga més gent, puja el número de places de l'activitat. Qui ja s'espera a la llista va primer.", refused.errors.full_messages.sole
  end

  test "somebody can be added after the sign-up has closed, and when the activity is over" do
    @activity.update! sign_up_closes_at: 1.minute.from_now
    travel 1.hour
    assert_equal "confirmed", by_hand.state
    travel_to @activity.ends_at + 1.day
    assert_equal "confirmed", by_hand(way: "cash", received_at: @activity.starts_at).state
    carry_out_all
    assert_empty mails
  end

  test "the same form that is sent twice adds one person, and what is not valid adds nobody" do
    by_hand browser: "one"
    [[booking(browser: "one"), "free", nil], [booking(name: ""), "free", nil], [booking, "card", nil], [booking, "cash", 2.days.from_now], [booking, "later_square", nil], [booking(adults: 0), "free", nil]].each do |refused, way, received_at|
      assert_not by_hand_or_not(refused, way:, received_at:)
      assert_predicate refused.errors, :any?
    end
    assert_equal [1, 0], [Booking.count, Payment.count]
  end

  test "nobody is added to an activity that is cancelled, nor for another price than the member read" do
    changed = booking
    seen = changed.price_now
    rates(:chestnuts_adult).update! price: 5000
    @activity.reload
    refused = booking
    assert_not by_hand_or_not(refused, way: "cash", seen:)
    assert_equal %i[other_total], reasons(refused)

    @activity.cancel by: @anna
    refused = booking
    assert_not by_hand_or_not(refused, way: "cash")
    assert_equal %i[no_list], reasons(refused)
    assert_equal [0, 0], [Booking.count, Payment.count]
  end

  test "a payment without its day says so in Catalan" do
    refused = booking
    assert_not by_hand_or_not(refused, way: "cash", received_at: nil)
    assert_equal ["Quin dia va pagar no pot estar en blanc"], refused.errors.full_messages
  end

  test "whoever has paid before the activity gets the details of the order, and whoever pays at the door does not" do
    before = by_hand(way: "cash")
    travel_to @activity.starts_at
    door = by_hand(way: "cash", received_at: Date.current)
    assert_equal [before.last_payment, nil], [before, door].map { it.messages.confirmation.sole.payment }
  end

  test "the details of the order do not leave with the confirmation when the receipt was undone before it" do
    booking = by_hand(way: "cash")
    payment = booking.last_payment
    assert payment.undo_receipt
    carry_out_all
    assert_equal 1, mails.size
    assert_empty mails.sole.attachments.map(&:filename).grep(/pdf/)
    assert_not_predicate payment.reload.order_details, :attached?
  end

  test "nothing leaves about a receipt that was undone when the activity is over by then" do
    assert by_hand(way: "cash").last_payment.undo_receipt
    @activity.update_columns starts_at: 3.hours.ago, ends_at: 1.hour.ago
    carry_out_all
    assert_empty mails
  end

  test "somebody can be added while others wait only when the sign-up has closed" do
    @activity.update! places: 1, sign_up_closes_at: 1.hour.from_now
    taken = by_hand
    in_line = waiting
    travel 2.hours
    taken.cancel
    assert_equal "waiting", in_line.reload.state
    assert_equal "confirmed", by_hand.state
  end

  test "somebody who signed up can be left without having to pay" do
    booking = confirmed(adults: 2)
    assert_not booking.make_free(seen: 1)
    assert booking.make_free(seen: 6000)
    assert_equal [0, false, "confirmed", nil], [booking.total, booking.unpaid?, booking.state, booking.way_to_pay]

    paid = by_hand(way: "cash")
    assert_not paid.make_free(seen: paid.total)
    assert_equal 3000, paid.reload.total
  end

  test "of a booking with a free ticket each one gets back what they paid, also after the price has changed" do
    TicketCode.create!(activity: @activity, code: "VOLUNTARIS", price: 0, uses: 1, added_by: @anna)
    booking = confirmed(adults: 2, code: "VOLUNTARIS")
    assert booking.money_came(way: "transfer", received_at: Date.current, seen: 3000, by: @anna), booking.errors.full_messages.to_s
    rates(:chestnuts_adult).update! price: 5000
    free, paid = booking.reload.attendees.partition(&:ticket_code).map(&:sole)

    assert booking.take_out(free)
    assert_empty Refund.all
    assert booking.cancel
    assert_equal [3000], Refund.all.map(&:amount)
    assert_equal [0, {}], Activity::Income.new(@activity).then { [it.of_sign_ups, it.by_way] }
    assert_equal 3000, paid.reload.amount
  end

  private

  def by_hand_or_not(booking, way: "free", received_at: Date.current, seen: booking.price_now) = booking.put_on_list(way:, received_at:, seen:, by: @anna)

  def by_hand(way: "free", received_at: Date.current, **)
    booking(**).tap { assert by_hand_or_not(it, way:, received_at:), it.errors.full_messages.to_s }
  end
end
