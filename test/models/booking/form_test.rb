require "test_helper"
require "support/sample_bookings"

class Booking::FormTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include SampleBookings

  setup { @activity = activities(:chestnuts) }

  test "the stock of all the products is counted once" do
    glove = @activity.rates.create!(category: "product", name_ca: "Guants", name_ja: "手袋", price: 500, stock: 1)
    apron = rates(:chestnuts_apron)
    asked = nil
    assert_queries_match(/FROM "booking_products".*GROUP BY/m, count: 1) do
      asked = Booking.asked_for(@activity.reload, places: {"adult" => "1"}, products: {glove.id => "3", apron.id => "2"})
    end
    assert_equal({glove.id => 1, apron.id => 2}, asked.numbers[:products])
  end

  test "whoever goes to the list after the activity got a price is asked about the mail" do
    @activity.rates.update_all price: 0
    @activity.update! places: 1
    held
    late = booking
    assert_not late.take_places
    assert_equal [:full], reasons(late)

    @activity.rates.update_all price: 3000
    assert_not late.wait
    assert_equal [:not_accepted], reasons(late)
    late.consent = Consent.read_in(late.questions)
    assert late.wait
  end

  test "the same browser holds one booking, and another person's stays" do
    @activity.update! places: 2
    held browser: "one"
    second = held(browser: "two")
    again = held(browser: "one")

    assert_equal [second, again].map(&:id).sort, Booking.held.ids.sort
    assert_equal ["full"], reasons(booking(adults: 2, browser: "two").tap { assert_not it.take_places }).map(&:to_s)
    assert Booking.exists?(second.id)
  end

  test "places whose time is over go to those who wait, and not again to the same browser" do
    @activity.update! places: 1
    late = held(browser: "one")
    first = waiting
    travel Booking::HELD_FOR + 1.second
    again = booking(browser: "one")
    assert_not again.take_places
    assert_equal [:full], reasons(again)
    assert_equal "held", late.reload.state
    look_for_unfinished_work
    assert_equal %w[lapsed offered], [late, first].map { it.reload.state }

    first.cancel
    held browser: "one"
    travel Booking::HELD_FOR + 1.second
    @activity.reload.update! places: 2
    second = held(browser: "one")
    third = held(browser: "one")
    assert_equal [false, true], [second, third].map { Booking.exists?(it.id) }
  end

  test "a booking comes with its hold, which can be gone a moment later" do
    secret = held(browser: "one").secret
    begun = assert_queries_count(1) { Booking.begun_in("one", activity: @activity) }
    opened = Booking.from_link(secret)
    Booking::Hold.delete_all
    assert_equal [nil, nil], [begun, opened].map(&:ended)
  end

  test "a time that ends while the places are counted leaves one booking" do
    first = held(browser: "one")
    again = booking(browser: "one")
    travel_on = -> { travel Booking::HELD_FOR + 1.second }
    again.define_singleton_method(:capacity) { |**asked| super(**asked).tap { travel_on.call } }
    assert again.take_places
    assert_not Booking.exists?(first.id)
  end

  test "whoever asks for the list again while a place is offered gets no second one" do
    offered = waiting(browser: "one", email_address: "nora@example.com")
    assert_equal "offered", offered.state
    2.times do
      again = booking(browser: "one", email_address: "nora@example.com")
      assert_not again.wait
      assert_equal [:waiting_already], reasons(again)
      assert offered.reload.accept
    end
    assert_equal 1, Booking.count
  end

  test "what somebody accepts by typing an address is kept, also when its owner accepted it before" do
    first = held(email_address: "nora@example.com")
    first.contact.consents.update_all proven: true

    assert_difference(-> { first.contact.consents.count }, 2) { held email_address: "nora@example.com" }
  end

  test "pressing twice on an offer is not refused" do
    offered = waiting
    twice = Booking.find(offered.id)
    assert offered.accept && offered.confirm(way_to_pay: "cash")
    assert twice.accept && twice.confirm(way_to_pay: "cash")
    assert_equal %w[confirmation offer waiting], twice.messages.map(&:kind).sort
  end

  test "what a browser holds or waits for in another activity stays" do
    other = activities(:dinner)
    other.update! phase: "details", sign_up_opens_at: 1.day.ago
    [@activity, other].each { held activity: it, browser: "one" }
    assert_equal 2, Booking.held.count

    [@activity, other].each { |activity| activity.update! places: 1 }
    [@activity, other].each { waiting activity: it, adults: 1, browser: "two", email_address: "nora@example.com" }
    assert_equal 2, Booking.waiting.count
  end

  test "a place that was offered is not given back by filling in the form again" do
    @activity.update! places: 2
    first = confirmed(adults: 2)
    offered = waiting(browser: "one")
    first.cancel
    assert offered.reload.accept

    held browser: "one"
    assert_equal "held", offered.reload.state
  end

  test "whoever asks for the list twice is in it once, and what was held goes" do
    @activity.update! places: 2
    confirmed
    held browser: "one", email_address: "nora@example.com"
    waiting adults: 2, browser: "one", email_address: "nora@example.com"
    assert_equal %w[confirmed waiting], Booking.pluck(:state).sort

    again = booking(browser: "one", email_address: "nora@example.com")
    assert_not again.wait
    assert_equal [:waiting_already], reasons(again)
    waiting browser: "one", email_address: "quim@example.com"
    waiting browser: "two", email_address: "nora@example.com"
  end

  test "a total that is not the one that was read is refused" do
    booking = held
    @activity.update! pay_later: %w[cash]

    assert_not booking.confirm(way_to_pay: "cash", seen: "2999")
    assert_equal [:other_total], reasons(booking)
    assert booking.confirm(way_to_pay: "cash", seen: "3000")
  end

  test "whoever pays later has until the date to cancel, or the one of the board, or the beginning" do
    booking = confirmed
    assert_equal @activity.starts_at - 7.days, booking.pay_by
    @activity.update! refund_until: @activity.starts_at - 3.days
    assert_equal @activity.starts_at - 3.days, booking.reload.pay_by
    @activity.update! pay_until: @activity.starts_at - 1.day
    assert_equal @activity.starts_at - 1.day, booking.reload.pay_by
    booking.update! confirmed_at: @activity.starts_at - 1.hour
    assert_equal @activity.starts_at, booking.pay_by
  end

  test "a date to pay or to cancel is not after the activity begins" do
    %i[pay_until refund_until].each do |name|
      assert_not @activity.update(name => @activity.starts_at + 1.minute), name
      assert_predicate @activity.errors[name], :any?
      assert @activity.reload.update(name => @activity.starts_at), name
    end
  end

  test "the dates to pay and to cancel go along with a copy" do
    @activity.update! pay_until: @activity.starts_at - 2.days, refund_until: @activity.starts_at - 3.days
    copy = @activity.duplicate(by: members(:anna), starts_at: "2128-10-31T16:00")

    assert_equal [copy.starts_at - 2.days, copy.starts_at - 3.days], copy.values_at(:pay_until, :refund_until)
  end

  test "each change that the person has to know leaves one mail, and what happens in the form none" do
    @activity.update! places: 2
    held.cancel
    booking = confirmed(adults: 2)
    waiting_one = waiting
    assert booking.take_out(booking.attendees.first)
    assert booking.reload.cancel
    held

    assert_equal %w[confirmation change cancellation].sort, booking.messages.map(&:kind).sort
    assert_equal %w[offer waiting], waiting_one.reload.messages.map(&:kind).sort
    assert_equal 5, Booking::Message.count
  end

  test "nobody is offered a place that cannot be paid, until it can" do
    only_paid_later
    @activity.update! places: 1
    first = confirmed
    in_line = waiting
    @activity.reload.update! pay_later: []
    first.cancel
    assert_equal "waiting", in_line.reload.state

    @activity.reload.update! pay_later: %w[cash]
    assert_equal "offered", in_line.reload.state
  end

  test "a place that became free while a text was withdrawn is offered when it is published again" do
    @activity.update! places: 1
    first = confirmed
    in_line = waiting
    phone = legal_texts(:contact_phone)
    editions = %w[ca ja].map { phone.reload.live_edition(it) }
    editions.each { phone.withdraw it.language, seen: it.mark }
    first.reload.cancel
    assert_equal "waiting", in_line.reload.state

    editions.first.reload.publish_again by: members(:anna)
    assert_equal "offered", in_line.reload.state
  end

  test "whoever is offered a place at once gets the offer, and not that they wait" do
    booking = waiting
    assert_equal "offered", booking.state

    assert_equal({"waiting" => false, "offer" => true}, booking.messages.to_h { [it.kind, it.current?] })
  end

  test "a mail that is no longer true does not leave" do
    LegalText.write_missing
    booking = confirmed
    ended = {"offer" => "lapsed", "change" => "cancelled", "cancellation" => "confirmed", "waiting" => "offered", "confirmation" => "cancelled"}
    ended.each do |kind, state|
      booking.update! state: state
      message = booking.messages.create!(kind:)
      message.carry_out
      assert_equal ["done", []], [message.reload.state, Fake::PostmarkGateway.sent], kind
    end
    booking.update! state: "held", offer_ends_at: 1.hour.from_now
    booking.create_hold! ends_at: 1.hour.from_now, due_at: 1.hour.from_now
    booking.messages.create!(kind: "offer").carry_out
    assert_equal 1, Fake::PostmarkGateway.sent.size

    booking.update! state: "confirmed"
    @activity.reload.cancel by: members(:anna)
    message = booking.reload.messages.create!(kind: "confirmation")
    message.carry_out
    assert_equal "done", message.reload.state
    assert_equal 1, Fake::PostmarkGateway.sent.size
    booking.update! state: "cancelled"
    booking.messages.create!(kind: "cancellation").carry_out
    assert_equal 2, Fake::PostmarkGateway.sent.size
  end

  test "whoever accepted an offer and then gives it up gets the mail about it" do
    booking = waiting
    assert booking.accept
    assert booking.cancel

    assert_includes booking.messages.map(&:kind), "cancellation"
  end

  test "an address that no mail reaches yet gets none, and leaves no incident" do
    booking = confirmed(email_address: "nora@example.org")
    booking.messages.sole.carry_out

    assert_equal ["done", []], [booking.messages.sole.state, Fake::PostmarkGateway.sent]
  end

  test "somebody without an address, because the person was deleted, gets no mail" do
    booking = confirmed
    booking.forget_person
    booking.messages.sole.carry_out

    assert_equal ["done", []], [booking.messages.sole.state, Fake::PostmarkGateway.sent]
  end
end
