require "test_helper"
require "support/paying"
require "support/sample_bookings"

class ChangesSinceTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include Paying
  include SampleBookings

  setup do
    LegalText.write_missing
    @moment = 1.day.from_now
  end

  test "only the money that came or went back after the moment" do
    before = paid
    travel_to @moment + 1.hour
    after = paid
    before.return_money "requested", amount: 1_000
    carry_out_all

    assert_equal [after, before.refunds.sole].to_set, records("payments").to_set
  end

  test "a refund that was asked for before the moment and done after it" do
    paid.then { it.return_money "requested", amount: 1_000 }
    travel_to @moment + 1.hour
    assert_empty records("payments")
    carry_out_all

    assert_equal [Refund.sole], records("payments")
  end

  test "money by hand counts from when it was noted down, whatever day it came" do
    booking = confirmed
    travel_to @moment + 1.day
    assert booking.money_came(way: "cash", received_at: @moment - 1.hour, seen: 3_000, by: members(:anna))

    assert_equal [booking.payments.sole], records("payments")
  end

  test "the sign-ups that were finished, given up or changed after the moment, once each" do
    kept, given_up, smaller = confirmed, confirmed, confirmed(adults: 2)
    travel_to @moment + 1.hour
    late = confirmed
    in_line = waiting
    held
    lapsed = held
    lapsed.update_columns state: "lapsed", waiting_since: Time.current
    assert given_up.cancel(by: nil, seen: given_up.standing), given_up.errors.full_messages.to_s
    assert smaller.reload.take_out(smaller.attendees.first, by: nil), smaller.errors.full_messages.to_s

    assert_equal [late, in_line, given_up, smaller].to_set, records("sign_ups").to_set
    assert_not_includes records("sign_ups"), kept
    assert_equal 4, records("sign_ups").size
  end

  test "somebody who never finished and gave up is no sign-up" do
    travel_to @moment + 1.hour
    booking = held
    booking.update_columns state: "cancelled", cancelled_at: Time.current

    assert_empty records("sign_ups")
  end

  test "who left the newsletter after the moment" do
    contact = contacts(:elna)
    contact.subscriptions.delete_all
    general, classes = %w[general classes].map { |subject| contact.subscriptions.create!(subject:, source: "site") }
    general.leave "asked", at: @moment - 1.minute
    classes.leave "complaint", at: @moment

    assert_equal [classes], records("departures")
  end

  private

  def paid = paying.tap { stripe_says "payment_intent.succeeded", it }.reload
  def records(list) = ChangesSince.new(@moment).list(list).map(&:record)
end
