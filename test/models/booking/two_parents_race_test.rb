require "test_helper"
require "support/at_once"
require "support/patufets"

# Two parents who press at once, with real transactions on two connections to the database file.
class Booking::TwoParentsRaceTest < ActiveSupport::TestCase
  include AtOnce
  include Patufets

  # Without a wait one has written before the other begins, and they never meet.
  module SlowLook
    def attendees_of_children(...) = super.tap { sleep 0.02 if Thread.current[:slow_look] }
  end
  Activity.prepend SlowLook

  self.use_transactional_tests = false

  # Two threads that load it at once would wait for each other.
  setup { Booking::HELD_FOR }

  setup do
    @session = activities(:castells)
    @pau = children(:pau).tap { it.update_columns birth_date: "2120-02-28" }
  end

  teardown do
    [Booking::Message, Booking::Hold, Booking::Product, Attendee, Booking, Consent, EdgePurge, GoogleCalendar].each(&:delete_all)
    children(:pau).update! birth_date: "2021-02-28"
  end

  test "the child is signed up once, and the other parent is told" do
    5.times do
      bookings = %i[merce jordi].map { booking_of(@pau, by: contacts(it)) }
      results = at_once do |number|
        Thread.current[:slow_look] = true
        bookings[number].take_places
      end

      assert_equal [false, true], results.sort_by(&:to_s)
      assert_equal %i[child_signed_up], reasons(bookings[results.index(false)])
      assert_equal 1, Attendee.where(child: @pau).count
      Booking.destroy_all
    end
  end
end
