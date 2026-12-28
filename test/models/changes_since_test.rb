require "test_helper"
require "support/paying"
require "support/query_count"
require "support/sample_bookings"

class ChangesSinceTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include Paying
  include QueryCount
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

  test "the file has who bought something in the old site that is no booking here" do
    sale = PastSale.create!(contact: contacts(:merce), kind: "shop", title: "Samarreta", sold_at: @moment)
    sale.payments.create!(amount: 2_000, accepts: [], way: Payment::OLD_SITE, status: "succeeded", received_at: @moment + 1.hour, state: "done")
    texts = -> { ChangesSince::Spreadsheet.new("payments", rows("payments")).rows.sole }

    assert_equal ["Samarreta", "Mercè Prova", "merce@example.com"], texts.call & ["Samarreta", "Mercè Prova", "merce@example.com"]
    sale.reload.forget_person
    assert_equal ["Samarreta", "Mercè Prova", "merce@example.com"], texts.call & ["Samarreta", "Mercè Prova", "merce@example.com"]
  end

  test "a refund asked for after the moment is there before it is done" do
    payment = paid
    travel_to @moment + 1.hour
    payment.return_money "requested", amount: 1_000

    assert_equal [payment.refunds.sole], records("payments")
  end

  test "a refund by hand counts from when it was marked as paid, whatever day was typed" do
    booking = confirmed
    assert booking.money_came(way: "cash", received_at: Time.current, seen: 3_000, by: members(:anna))
    booking.payments.sole.return_money "requested", amount: 1_000
    reimbursement = Refund.sole.reimbursement
    travel_to @moment + 1.hour
    assert_empty records("payments")
    assert reimbursement.pay(seen: reimbursement.mark, paid_by: members(:anna), paid_on: Date.current, payment_method: "cash"), reimbursement.errors.full_messages.to_s

    assert_equal [[Refund.sole, Time.current]], rows("payments").map { [it.record, it.at] }
  end

  test "money by hand counts from when it was noted down, whatever day it came" do
    booking = confirmed
    travel_to @moment + 1.day
    assert booking.money_came(way: "cash", received_at: @moment - 1.hour, seen: 3_000, by: members(:anna))

    assert_equal [[booking.payments.sole, Time.current]], rows("payments").map { [it.record, it.at] }
  end

  test "the sign-ups that were finished, given up or changed after the moment, once each" do
    kept, given_up, smaller = confirmed, confirmed, confirmed(adults: 2)
    travel_to @moment + 1.hour
    late = confirmed
    in_line = waiting
    held
    lapsed = held
    accepting = held
    accepting.update_columns waiting_since: Time.current
    lapsed.update_columns state: "lapsed", waiting_since: Time.current
    assert given_up.cancel(by: nil, seen: given_up.standing), given_up.errors.full_messages.to_s
    assert smaller.reload.take_out(smaller.attendees.first, by: nil), smaller.errors.full_messages.to_s

    assert_equal [late, in_line, accepting, given_up, smaller].to_set, records("sign_ups").to_set
    assert_not_includes records("sign_ups"), kept
    assert_equal 5, records("sign_ups").size
  end

  test "each row has the last time that something happened, and they are in that order" do
    first, second = confirmed, confirmed
    travel_to @moment + 1.hour
    third = confirmed
    travel 1.hour
    assert third.cancel(by: nil, seen: third.standing)
    assert second.cancel(by: nil, seen: second.standing)
    [second, *second.attendees].each { it.update_columns cancelled_at: 30.minutes.ago }

    assert_equal [[second, 30.minutes.ago], [third, Time.current]], rows("sign_ups").map { [it.record, it.at] }
    assert_not_includes records("sign_ups"), first
  end

  test "somebody who never finished and gave up is no sign-up" do
    travel_to @moment + 1.hour
    booking = held
    booking.update_columns state: "cancelled", cancelled_at: Time.current

    assert_empty records("sign_ups")
  end

  test "a longer list needs no more queries" do
    travel_to @moment + 1.hour
    few = nil
    2.times do |round|
      2.times do
        payment = paid
        payment.return_money "requested", amount: 100
        confirmed(aprons: 1)
        Contact.for("#{SecureRandom.hex 4}@example.com", language: "ca").tap { it.subscriptions.create!(subject: "general", source: "site").leave "asked" }
      end
      counts = ChangesSince::LISTS.map { |list| queries { ChangesSince::Spreadsheet.new(list, rows(list)).rows } }
      few ||= counts
      assert_equal few, counts if round == 1
    end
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
  def rows(list) = ChangesSince.new(@moment).list(list)
  def records(list) = rows(list).map(&:record)
end
