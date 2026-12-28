require "test_helper"
require "support/sample_bookings"

class TicketCodeTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include SampleBookings

  setup do
    LegalText.write_missing
    @activity = activities(:chestnuts)
    @code = ticket_code
  end

  test "a code makes one ticket of a booking free, the one for which it saves most" do
    coded = held(adults: 1, minors: 1, code: " volunt\u3000aris ")
    assert_equal [["adult", 0, @code], ["minor", 1500, nil]], coded.attendees.map { [it.category, it.amount, it.ticket_code] }.sort
    assert_equal 1500, coded.total
  end

  test "a reduced ticket costs what the code says" do
    ticket_code code: "MEITAT", price: 1000
    assert_equal 1000, held(code: "meitat").total
    assert_equal 1000, held(minors: 1, adults: 0, code: "meitat").total
  end

  test "a code that is unknown, withdrawn or of another activity is refused, and so is one that saves nothing" do
    ticket_code code: "ALTRA", activity: activities(:secret)
    ticket_code code: "RETIRAT"
    @activity.ticket_codes.find_by!(code: "RETIRAT").withdraw
    %w[INVENTAT ALTRA RETIRAT].each { assert_refused :code_unknown, booking(code: it) }
    assert_refused :code_saves_nothing, booking(adults: 0, infants: 1, code: "VOLUNTARIS")
    assert_empty Booking.all
  end

  test "each use is one booking, and a booking that ends gives it back" do
    first, = held(code: "VOLUNTARIS"), held(code: "VOLUNTARIS")
    assert_equal 0, @code.left
    assert_refused :code_used_up, booking(code: "VOLUNTARIS")

    first.cancel
    assert_equal 1, @code.left
    held code: "VOLUNTARIS"
  end

  test "whoever waits keeps the use of the code, and pays what it says when a place is free" do
    @code.update! uses: 1
    @activity.update! places: 1
    last = held
    first = waiting(code: "VOLUNTARIS")
    assert_not booking(code: "VOLUNTARIS").wait

    last.cancel
    assert first.reload.accept
    assert_equal 0, first.total
    assert first.confirm
  end

  test "whoever goes back in the form does not use the code twice" do
    @code.update! uses: 1
    begun = held(code: "VOLUNTARIS", browser: "one")
    again = booking(browser: "one").tap { it.repeat_answers begun }
    assert_equal "VOLUNTARIS", again.code
    assert again.take_places, again.errors.full_messages.to_s
    assert_equal [1, 0], [Booking.count, again.total]
  end

  test "whoever goes back in the form keeps a code that was withdrawn meanwhile, and nobody else gets it" do
    begun = held(code: "VOLUNTARIS", browser: "one")
    @code.withdraw
    again = booking(browser: "one").tap { it.repeat_answers begun }
    assert again.take_places, again.errors.full_messages.to_s
    assert_equal 0, again.total
    assert_refused :code_unknown, booking(code: "VOLUNTARIS", browser: "two")
  end

  test "a payment that comes too late does not use a code again that somebody else has used" do
    @code.update! uses: 1, price: 1000
    late = held(code: "VOLUNTARIS")
    late.update_columns state: "lapsed", contact_id: contacts(:roger).id
    payment = Payment.create!(payable: late, amount: 1000, accepts: %w[card], due_at: 1.hour.from_now, status: "succeeded", received_at: Time.current)
    held code: "VOLUNTARIS"
    late.reload.paid payment
    assert_equal ["lapsed", "not_expected", 1], [late.reload.state, payment.refunds.sole.reason, @code.used]
  end

  test "a code that is withdrawn stays with whoever has used it" do
    coded = held(code: "VOLUNTARIS")
    @code.withdraw
    assert coded.confirm
    assert_equal [0, @code], [coded.total, coded.ticket_code]
  end

  test "a code is written without spaces and in capitals, and one is made when nobody writes it" do
    assert_equal "PRE-2126", ticket_code(code: " pre - ２１２６ ").code
    made = Array.new(2) { ticket_code(code: "").code }
    assert_equal 2, made.uniq.size
    made.each { assert_match(/\A[A-HJKMNP-Z2-9]{8}\z/, it) }
    assert_not TicketCode.new(activity: @activity, added_by: members(:anna), code: "VOLUNTARIS", price: 0, uses: 1).valid?
  end

  test "a code has to save something, and be used at least once" do
    refused = TicketCode.new(activity: @activity, added_by: members(:anna), price: 3000, uses: 0).tap(&:validate)
    assert_equal %i[price uses], refused.errors.attribute_names.sort
    refused = TicketCode.new(activity: @activity, added_by: members(:anna), code: "A_B", price: 0, uses: TicketCode::MOST_USES + 1).tap(&:validate)
    assert_equal %i[code uses], refused.errors.attribute_names.sort.uniq
  end

  private

  def ticket_code(code: "VOLUNTARIS", price: 0, uses: 2, activity: @activity) = TicketCode.create!(activity:, code:, price:, uses:, added_by: members(:anna))

  def assert_refused(reason, booking)
    assert_not booking.take_places
    assert_equal [reason], reasons(booking)
  end
end
