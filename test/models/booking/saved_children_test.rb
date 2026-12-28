require "test_helper"
require "support/patufets"
require "support/paying"

class Booking::SavedChildrenTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include Patufets
  include Paying

  setup { two_weeks_before_the_session }

  test "each child costs the same and brings what the family has saved" do
    booking = session_confirmed(@pau, @nil)
    pau, nil_ = booking.reload.attendees.sort_by(&:age)

    assert_equal 3000, booking.total
    assert_equal ["Pau Inventat", 5, "infant", "Cacauets", true, 1500], [pau.name, pau.age, pau.category, pau.allergies, pau.photos_allowed, pau.amount]
    # His birthday is the day after.
    assert_equal ["Nil Inventat", 8, "minor", false], [nil_.name, nil_.age, nil_.category, nil_.photos_allowed]
  end

  test "a child without an answer about photos counts as a no, and the answer stays that of the family" do
    session_confirmed @laia, @nil
    assert_equal [false, false], Attendee.where(child: [@laia, @nil]).map(&:photos_allowed)
    assert_empty PhotoRefusal.where(contact: contacts(:merce))

    photo = photos(:hill).tap { it.update_columns created_at: @session.ends_at }
    assert_equal ["Child/#{@laia.id}", "Child/#{@nil.id}"].sort, @session.reload.photo_refusals(photo).map(&:key).sort
    # Also when who signed them up is not in the family any more.
    contacts(:merce).update! family: nil
    assert_equal 2, Activity.find(@session.id).photo_refusals(photo).size
    [@laia, @nil].each { it.update! photos_allowed: true }
    assert_empty Activity.find(@session.id).photo_refusals(photo)
  end

  test "a child is signed up once for a session, whichever parent does it" do
    first = session_confirmed(@pau)
    second = booking_of(@pau, @laia, by: contacts(:jordi))
    %i[take_places wait].each do |way|
      assert_not second.public_send(way)
      assert_equal %i[child_signed_up], reasons(second)
    end

    assert booking_of(@laia, by: contacts(:jordi)).take_places
    assert first.reload.take_out(first.attendees.sole)
    assert booking_of(@pau, by: contacts(:jordi)).take_places
  end

  test "the same child can come to another session" do
    session_confirmed @pau
    other = Term::NewSession.new(term: terms(:autumn_2126), title: "L'escola", starts_at: "2027-02-14T10:00", ends_at: "2027-02-14T12:00", price: 1500).tap { it.save(by: nil) }.activity
    assert_empty other.attendees_of_children([@pau.id])
  end

  test "whoever goes back in the form is not refused because of what the same browser holds" do
    assert booking_of(@pau, browser: "a").take_places
    assert booking_of(@pau, @laia, browser: "a").take_places
    assert_equal [2, 1], [Attendee.where.not(child: nil).count, Booking.held.count]
    assert_not booking_of(@pau, browser: "b").take_places
  end

  test "a form that nobody finished does not keep the child from being signed up" do
    left = booking_of(@pau).tap(&:take_places)
    travel 30.minutes
    assert_equal "held", left.reload.state
    assert booking_of(@pau, by: contacts(:jordi)).take_places
  end

  test "a payment that is still under way keeps the child, also after the half hour" do
    parts(:card_payments).switch_on
    paying = booking_of(@pau).tap { assert it.take_places }
    assert paying.go_to_pay(seen: paying.total)
    paying.begin_payment("card").start
    travel 31.minutes
    other = booking_of(@pau, by: contacts(:jordi))
    assert_not other.take_places
    assert_equal %i[child_signed_up], reasons(other)
  end

  test "a guest with the name of a saved child has not answered about photos" do
    booking = booking_of(@pau)
    booking.attendees.build category: "infant", name: "Pau", age: 4
    booking.consent = Consent.read_in(booking.questions)
    assert booking.take_places, booking.errors.full_messages.to_s
    assert booking.confirm(way_to_pay: "cash")
    [@laia, @nil].each { it.update! photos_allowed: true }

    photo = photos(:hill).tap { it.update_columns created_at: @session.ends_at }
    guest = booking.attendees.find { it.child_id.nil? }
    assert_includes Activity.find(@session.id).photo_refusals(photo).map(&:key), "Attendee/#{guest.id}"
  end

  test "a child who accepted the place of the list stays signed up when the time of the offer has passed" do
    @session.update! places: 1
    taken = session_confirmed(@laia)
    waiting = booking_of(@pau).tap(&:wait)
    assert taken.reload.cancel
    assert waiting.reload.accept, waiting.errors.full_messages.to_s
    assert waiting.confirm(way_to_pay: "cash"), waiting.errors.full_messages.to_s
    @session.update! places: 5
    travel 2.days

    assert_not booking_of(@pau, by: contacts(:jordi)).take_places
  end

  test "money that comes too late does not sign up a child who has a place already" do
    parts(:card_payments).switch_on
    late = booking_of(@pau).tap { assert it.take_places }
    assert late.go_to_pay(seen: late.total)
    payment = late.begin_payment("card").tap(&:start)
    pay_at_stripe payment
    late.update_columns state: "lapsed"
    session_confirmed @pau, by: contacts(:jordi)
    stripe_says "payment_intent.succeeded", payment

    assert_equal ["lapsed", 1500], [late.reload.state, payment.reload.refunds.sole.amount]
  end

  test "a child who is not saved is counted by age, as in any other activity" do
    guest = Booking.asked_for(@session, places: {"infant" => "1"}, products: {}, contact: contacts(:merce))
    assert_equal [1, true], [guest.attendees.size, guest.attendees.sole.asked_age?]
    assert_equal({places: {"infant" => 1}, products: {}, children: []}, guest.choices)
  end

  test "why a child cannot be picked" do
    session_confirmed @pau
    @laia.update_columns birth_date: nil
    @nil.update! birth_date: "2005-01-01"
    assert_equal [:signed_up, :no_birth_date, :other_age], @session.picks([@pau, @laia.reload, @nil]).map(&:reason)
  end

  test "what a family writes later leaves the booking as it was" do
    booking = session_confirmed(@pau)
    @pau.update! name: "Pau Canviat", allergies: nil
    assert_equal ["Pau Inventat", "Cacauets"], booking.attendees.sole.reload.values_at(:name, :allergies)
  end

  test "a child who still has to come stays, and afterwards deleting it leaves only how many came" do
    booking = session_confirmed(@pau)
    assert_not @pau.destroy
    assert_match(/apuntada a una sessió/, @pau.errors[:base].sole)

    travel_to @session.ends_at + 1.minute
    @pau.destroy!
    assert_equal [nil, nil, nil, nil], booking.attendees.sole.reload.values_at(:child_id, :name, :allergies, :age)
  end

  # Until 17 January at 10:00 the money goes back by itself.
  test "whoever cancels eight days before gets the money back at once, and four days before the board decides" do
    early, late = [@pau, @laia].map { |child| session_confirmed(child).tap { pay_in_cash it } }
    travel_to Time.zone.local(2027, 1, 16, 12)
    assert early.reload.cancel
    assert_equal [1500, true], early.payments.sole.refunds.sole.then { [it.amount, it.by_hand?] }

    travel_to Time.zone.local(2027, 1, 20, 12)
    assert late.reload.cancel(reason: "Té febre")
    assert_equal [0, 1], [late.payments.sole.refunds.count, late.refund_requests.count]
  end

  test "a session that is called off gives back what each family paid, in cash too" do
    bookings = [session_confirmed(@pau, @laia), session_confirmed(@nil, by: contacts(:jordi))].each { pay_in_cash it }
    assert @session.reload.cancel(by: members(:anna))
    list = Activity::RefundList.new(@session)
    assert list.confirm(by: members(:anna), seen: list.mark)

    assert_equal [3000, 1500], bookings.map { it.reload.payments.sole.refunds.sole.amount }
    assert_equal [3000, 1500], [contacts(:merce), contacts(:jordi)].map { it.reload.pending_reimbursement.owed }
  end

  private

  def pay_in_cash(booking) = assert(booking.reload.money_came(way: "cash", received_at: Time.current, seen: booking.total, by: members(:anna)), booking.errors.full_messages.to_s)
end
