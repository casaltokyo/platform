require "test_helper"
require "support/at_once"
require "support/sample_bookings"

# Two writers at once, with real transactions on two connections to the database file.
class Activity::CapacityRaceTest < ActiveSupport::TestCase
  include AtOnce
  include SampleBookings

  # Without a wait one writer has counted and written before the other begins, and they never meet.
  module SlowCount
    def of(...) = super.tap { sleep 0.02 if Thread.current[:slow_count] }
  end
  Activity::Capacity.singleton_class.prepend SlowCount

  self.use_transactional_tests = false

  setup { Booking::HELD_FOR }

  teardown do
    [Booking::Message, Booking::Hold, Booking::Product, Attendee, Booking, BoardNotice, EdgePurge, GoogleCalendar].each(&:delete_all)
    Contact.all.select { it.name == "Persona Prova" }.each(&:destroy!)
  end

  test "of two people who ask for the last place at the same moment one gets it, and the other can wait" do
    activities(:chestnuts).update! places: 1

    5.times do
      bookings = Array.new(2) { booking }
      results = counting_at_once { bookings[it].take_places }

      assert_equal [false, true], results.sort_by(&:to_s)
      refused = bookings[results.index(false)]
      assert_equal %i[full], reasons(refused)
      assert refused.wait
      assert_equal "waiting", refused.state
      assert_equal 1, Booking.taking_places.count
      Booking.destroy_all
    end
  end

  test "of two people who ask for the last product one gets it, though there are places" do
    rates(:chestnuts_apron).update! stock: 1

    5.times do
      bookings = Array.new(2) { booking aprons: 1 }
      assert_equal [false, true], counting_at_once { bookings[it].take_places }.sort_by(&:to_s)
      Booking.destroy_all
    end
  end

  test "two places that become free at the same moment are offered once each" do
    activities(:chestnuts).update! places: 2
    taken = Array.new(2) { held }
    line = Array.new(3) { waiting }

    assert_equal [true, true], counting_at_once { Booking.find(taken[it].id).cancel }
    assert_equal %w[offered offered waiting], line.map { it.reload.state }
  end

  test "what a request read before does not hide a place that somebody else took meanwhile" do
    activity = activities(:chestnuts)
    ApplicationRecord.cache do
      assert_equal 25, Activity::Capacity.of(activity).places_left
      Thread.new { Rails.application.executor.wrap { held } }.join
      assert_equal 24, Activity::Capacity.of(activity).places_left
    end
  end

  test "a place that is confirmed while its time ends is either confirmed or given back, never both" do
    activities(:chestnuts).update! places: 1, pay_later: %w[cash]

    8.times do |round|
      place = held
      place.hold.update_columns due_at: 0.3.seconds.from_now, ends_at: 0.3.seconds.from_now
      results = at_once do |number|
        sleep(number.zero? ? 0.27 + round * 0.01 : 0.305)
        number.zero? ? Booking.find(place.id).confirm(way_to_pay: "cash") : Booking::Hold.find_by(booking: place)&.carry_out
      end

      assert_equal results.first ? "confirmed" : "lapsed", place.reload.state
      Booking.destroy_all
    end
  end

  private

  def counting_at_once
    at_once do |number|
      Thread.current[:slow_count] = true
      yield number
    end
  end
end
