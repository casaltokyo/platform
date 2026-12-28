require "test_helper"
require "support/at_once"
require "support/sample_bookings"

# Two writers at once, with real transactions on two connections to the database file.
class TicketCodeRaceTest < ActiveSupport::TestCase
  include AtOnce
  include SampleBookings

  # Without a wait one writer has counted and written before the other begins, and they never meet.
  module SlowCount
    def left(...) = super.tap { sleep 0.02 if Thread.current[:slow_count] }
  end
  TicketCode.prepend SlowCount

  self.use_transactional_tests = false

  setup { Booking::HELD_FOR }

  teardown do
    [Booking::Message, Booking::Hold, Attendee, Booking, TicketCode, EdgePurge, GoogleCalendar].each(&:delete_all)
    Contact.all.select { it.name == "Persona Prova" }.each(&:destroy!)
  end

  test "of two people who write the code for its last use at the same moment one gets it" do
    code = TicketCode.create!(activity: activities(:chestnuts), code: "ULTIM", price: 0, uses: 1, added_by: members(:anna))

    5.times do
      bookings = Array.new(2) { booking code: "ULTIM" }
      results = at_once do |number|
        Thread.current[:slow_count] = true
        bookings[number].take_places
      end

      assert_equal [false, true], results.sort_by(&:to_s)
      assert_equal %i[code_used_up], reasons(bookings[results.index(false)])
      assert_equal [1, 0], [code.used, code.left]
      Booking.destroy_all
    end
  end
end
