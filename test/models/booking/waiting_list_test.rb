require "test_helper"
require "support/paying"
require "support/sample_bookings"

class Booking::WaitingListTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include Paying
  include SampleBookings

  setup do
    freeze_time
    @activity = activities(:chestnuts)
    @activity.update! places: 4, pay_later: %w[cash]
    @full = confirmed(adults: 3)
    @last = held
  end

  test "a place that becomes free is offered to the first for a day, and then to the next" do
    first, second = waiting, waiting
    @last.cancel
    assert_equal [%w[offered waiting], 24.hours.from_now], [states(first, second), first.reload.hold.due_at]

    let_go_by 24.hours - 1.minute
    assert_equal %w[offered waiting], states(first, second)
    let_go_by 1.minute
    assert_equal %w[lapsed offered], states(first, second)
  end

  test "a family of three is skipped for one free place, and keeps its position" do
    family, single = waiting(adults: 3), waiting
    since = family.waiting_since
    @last.cancel
    assert_equal %w[waiting offered], states(family, single)

    travel 1.hour
    later = waiting(adults: 3)
    @full.reload.cancel
    assert_equal %w[offered waiting], states(family, later)
    assert_equal since, family.waiting_since
  end

  test "somebody new does not get the place that was offered, and gets one that fits nobody who waits" do
    waiting adults: 3
    @last.cancel
    newcomer = held
    waiting

    assert_equal "held", newcomer.state
    newcomer.cancel
    assert_not booking.take_places
  end

  test "an offer never outlives the closing of the sign-up, also when it is moved after the offer" do
    first, second = waiting, waiting
    travel_to @activity.sign_up_ends_at - 2.hours
    @last.reload.cancel
    assert_equal @activity.sign_up_ends_at, first.reload.hold.due_at
    let_go_by 2.hours
    assert_equal %w[lapsed waiting], states(first, second)
    assert_not first.accept
  end

  test "an offer that the board cut short cannot be accepted, and one that it let go on can" do
    first = waiting
    @last.cancel
    closes_at = @activity.sign_up_closes_at
    @activity.reload.update! sign_up_closes_at: 1.hour.from_now
    travel 2.hours
    assert_not first.reload.accept
    assert_equal %i[offer_ended], reasons(first)

    @activity.reload.update! sign_up_closes_at: closes_at
    assert first.reload.accept
  end

  test "an offer ends earlier when the board closes the sign-up earlier" do
    first = waiting
    @last.cancel
    @activity.reload.update! sign_up_closes_at: 1.hour.from_now
    assert_equal @activity.sign_up_closes_at, first.reload.hold.due_at
    assert_operator first.hold.due_at, :<=, 1.hour.from_now

    let_go_by 1.hour
    assert_equal ["lapsed", 1], [first.reload.state, Activity::Capacity.of(@activity).places_left]
  end

  test "whoever has accepted an offer also has until the new closing, and whoever took places without one keeps the half hour" do
    first = waiting
    @last.cancel
    assert first.reload.accept
    @activity.reload.update! places: 5
    newcomer = held
    travel_to Time.current.change(sec: 0) + 1.minute
    @activity.reload.update! sign_up_closes_at: 10.minutes.from_now
    assert_equal 10.minutes.from_now, first.reload.hold.due_at
    assert_operator newcomer.reload.hold.due_at, :>, 25.minutes.from_now

    @activity.reload.update! sign_up_closes_at: 5.days.from_now
    assert_equal 10.minutes.from_now, first.reload.hold.due_at
    travel 10.minutes
    assert_not first.confirm(way_to_pay: "cash")
    assert_equal %i[too_late], reasons(first)
  end

  test "an offer whose end was that of the sign-up goes on when the sign-up does" do
    first = waiting
    @activity.reload.update! sign_up_closes_at: 2.hours.from_now
    @last.cancel
    @activity.reload.update! sign_up_closes_at: 10.days.from_now
    assert_equal 24.hours.from_now, first.reload.hold.due_at
    let_go_by 2.hours

    assert_equal ["offered", 22.hours.from_now], [first.reload.state, first.hold.due_at]
  end

  test "an offer that is accepted after an hour and not paid is still open an hour later" do
    first, second = waiting, waiting
    @last.cancel
    ends_at = 24.hours.from_now
    travel 1.hour
    assert first.reload.accept
    assert_equal ["held", 30.minutes.from_now], [first.state, first.hold.due_at]
    let_go_by 1.hour
    assert_equal [%w[offered waiting], ends_at], [states(first, second), first.reload.hold.due_at]

    assert first.accept
    assert first.confirm(way_to_pay: "cash")
    let_go_by 2.days
    assert_equal %w[confirmed waiting], states(first, second)
  end

  test "an accepted offer is not accepted again, at another price, while it is being paid" do
    first = waiting
    @last.cancel
    assert first.reload.accept
    payment = first.begin_payment("card").tap(&:start)
    travel 31.minutes
    rates(:chestnuts_adult).update! price: 5000
    assert_not first.reload.accept
    assert_equal %i[payment_ending], reasons(first)
    assert_equal 3000, first.reload.total

    assert_not first.go_to_pay(seen: 3000)
    assert_equal %i[too_late], reasons(first)
    stripe_says "payment_intent.succeeded", payment, status: "succeeded", amount_received: 3000
    assert_equal "confirmed", first.reload.state
  end

  test "an offer that is accepted one minute before its end leaves that minute, and is not renewed" do
    first, second = waiting, waiting
    @last.cancel
    travel 24.hours - 1.minute
    assert first.reload.accept
    assert_equal 1.minute.from_now, first.hold.due_at

    let_go_by 1.minute
    assert_equal %w[lapsed offered], states(first, second)
  end

  test "an offer that is accepted before the sign-up closes is not renewed after it" do
    first = waiting
    travel_to @activity.sign_up_ends_at - 10.minutes
    @last.reload.cancel
    assert first.reload.accept
    assert_equal 10.minutes.from_now, first.hold.due_at
    let_go_by 10.minutes

    assert_equal "lapsed", first.reload.state
  end

  test "whoever waits pays the price of the day of the answer" do
    first = waiting
    assert_equal 0, first.total
    rates(:chestnuts_adult).update! price: 3500
    @last.cancel
    assert first.reload.accept

    assert_equal 3500, first.total
  end

  test "an offer of an age that is no longer on offer is not accepted" do
    first = waiting(adults: 0, minors: 1)
    @last.cancel
    assert_equal "offered", first.reload.state
    @activity.reload.rates.minor.sole.destroy!

    assert_not first.reload.accept
    assert_equal %i[not_on_offer], reasons(first)
  end

  test "an offer is accepted once the person whose age is no longer on offer was taken out" do
    @full.reload.take_out @full.attendees.first
    first = waiting(adults: 1, minors: 1)
    @last.reload.cancel
    assert_equal "offered", first.reload.state
    @activity.reload.rates.minor.sole.destroy!

    assert first.reload.take_out(first.attendees.find(&:child?))
    assert first.accept
  end

  test "a second click on accept is not refused, and gives no more time" do
    first = waiting
    @last.cancel
    assert first.reload.accept
    ends_at = first.hold.due_at
    travel 1.minute
    assert first.accept
    assert_equal ["held", ends_at], [first.state, first.hold.due_at]
  end

  test "an offer can be accepted again when its half hour is over and the job has not looked yet" do
    first = waiting
    @last.cancel
    assert first.reload.accept
    travel 30.minutes

    assert first.reload.accept
    assert_equal 30.minutes.from_now, first.hold.due_at
    look_for_unfinished_work
    assert_equal "held", first.reload.state
  end

  test "an activity that was read before the closing was moved does not make an offer longer" do
    first = waiting
    @last.cancel
    read_before = Activity.find(@activity.id)
    @activity.reload.update! sign_up_closes_at: 2.hours.from_now
    closes_at = @activity.sign_up_closes_at
    assert_equal closes_at, first.reload.hold.ends_at

    read_before.update! starts_at: read_before.starts_at + 1.hour
    assert_equal closes_at, first.reload.hold.ends_at
  end

  test "a try that failed to give the places back counts as no time for whoever had accepted" do
    first = waiting
    @last.cancel
    assert first.reload.accept
    first.update_columns language: "xx"
    travel 30.minutes
    look_for_unfinished_work
    first.update_columns language: "ca"
    assert_operator first.reload.hold.due_at, :>, first.hold.ends_at

    @activity.reload.update! sign_up_closes_at: 2.hours.from_now
    assert_not first.reload.confirm(way_to_pay: "cash")
    assert_equal %i[too_late], reasons(first)

    first.hold.update_columns due_at: 1.minute.from_now
    assert first.accept
    assert_equal 30.minutes.from_now, first.hold.ends_at
  end

  test "an activity that was read before somebody else changed it offers nothing by what it said then" do
    first = waiting
    read_before = Activity.find(@activity.id)
    @activity.reload.update! places: 3
    @last.reload.cancel
    read_before.update! hidden_at: Time.current

    assert_equal "waiting", first.reload.state
    assert_equal "none", @activity.reload.availability
  end

  test "those who wait come before somebody new when the sign-up opens again" do
    first = waiting
    @activity.reload.update! sign_up_opens_at: 1.hour.from_now
    @last.reload.cancel
    assert_equal "waiting", first.reload.state
    travel 1.hour

    newcomer = booking
    assert_not newcomer.take_places
    assert_equal %i[full], reasons(newcomer)
    assert_equal "offered", first.reload.state
  end

  test "an offer ends earlier when the activity itself begins earlier" do
    @activity.reload.update! sign_up_closes_at: nil
    first = waiting
    @last.reload.cancel
    @activity.reload.update! starts_at: 2.hours.from_now, ends_at: 3.hours.from_now

    assert_equal @activity.starts_at, first.reload.hold.due_at
  end

  test "whoever gives up part of a booking makes place for the list" do
    single = waiting
    @full.reload.take_out @full.attendees.first
    assert_equal "offered", single.reload.state
  end

  test "whoever gives up an offer leaves it to the next, and whoever leaves the list changes nothing" do
    first, second, third = Array.new(3) { waiting }
    @last.cancel
    first.reload.cancel
    third.cancel

    assert_equal %w[cancelled offered cancelled], states(first, second, third)
  end

  test "more places go to the list as soon as the board saves them, also to whoever wanted a product that has gone" do
    rates(:chestnuts_apron).update! stock: 1
    first, second = waiting, waiting(aprons: 1)
    @last.cancel
    assert_equal %w[offered waiting], states(first, second)
    first.cancel
    assert_equal ["offered", 4200], [second.reload.state, second.price_now]
    second.cancel

    third = waiting(aprons: 1)
    assert_equal "offered", third.state
    fourth = waiting(aprons: 1)
    @activity.reload.update! places: 5
    assert_equal ["offered", 3000, nil], [fourth.reload.state, fourth.price_now, fourth.obstacle]
  end

  test "the last product goes once, also when the same browser waits and holds another booking" do
    rates(:chestnuts_apron).update! stock: 1
    @activity.update! places: 5
    waits = waiting(adults: 2, aprons: 1, browser: "one")
    holds = held(aprons: 1, browser: "one")
    @activity.reload.update! places: 7

    assert_equal ["offered", 6000, "held"], [waits.reload.state, waits.price_now, holds.reload.state]
  end

  test "a product that was taken out while waiting does not use up the one that is left" do
    first = waiting(aprons: 2)
    rates(:chestnuts_apron).update! stock: 1
    first.take_out first.products.first
    @last.cancel

    assert_equal ["offered", 4200], [first.reload.state, first.price_now]
  end

  test "more of a product goes to the list of an activity that sells products alone" do
    @activity.reload.update! most_adults: 0, most_minors: 0, most_infants: 0
    rates(:chestnuts_apron).update! stock: 1
    held people: [], aprons: 1
    buyer = waiting(people: [], aprons: 1)
    assert_equal "waiting", buyer.state

    @activity.reload.update! most_adults: 9, places: 20
    assert_equal ["waiting", 1], [buyer.reload.state, buyer.pieces.size]
    @activity.reload.update! rates_attributes: {"0" => {"id" => rates(:chestnuts_apron).id, "category" => "product", "name_ca" => "Davantal", "name_ja" => "エプロン", "price" => "1200", "stock" => "2"}}
    assert_equal ["offered", 1200], [buyer.reload.state, buyer.price_now]
  end

  test "somebody who asks to wait when a place is free already gets the offer at once" do
    @last.cancel
    assert_equal "offered", waiting.state
  end

  test "after the sign-up has closed a free place is offered to nobody" do
    first = waiting
    travel_to @activity.sign_up_ends_at
    @last.reload.cancel
    @activity.reload.update! places: 9

    assert_equal "waiting", first.reload.state
  end

  test "the list moves when the time of somebody else is over" do
    first = waiting
    let_go_by 30.minutes
    assert_equal %w[confirmed lapsed offered], states(@full, @last, first)
  end

  private

  def states(*bookings) = bookings.map { it.reload.state }

  def let_go_by(time)
    travel time
    look_for_unfinished_work
  end
end
