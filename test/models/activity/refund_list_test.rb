require "test_helper"
require "support/paying"
require "support/sample_bookings"

class Activity::RefundListTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include Paying
  include SampleBookings

  setup do
    LegalText.write_missing
    @activity = activities(:chestnuts)
    @anna = members(:anna)
  end

  test "a card that the old site charged at Square asks nothing of Stripe" do
    paid.payments.sole.update_columns way: Payment::OLD_SITE, stripe_id: nil
    @activity.reload.cancel by: @anna
    STRIPE.available = 0

    assert_equal [3_000, 0, 3_000, 0], [list.total, list.online, list.by_hand, list.missing_at_stripe]
  end

  test "one paid by card, one in cash and one that got a part back already: what Stripe has to give, and what is missing there" do
    by_card, partly = paid(adults: 2), paid
    in_cash = confirmed
    assert in_cash.money_came(way: "cash", received_at: Date.current, seen: in_cash.total, by: @anna)
    owes_still = confirmed
    partly.payments.sole.refund_by_member(by: @anna, seen: 3000, amount: 1000, reason: "other", note: "Un detall")
    carry_out_all
    assert_empty list.bookings
    @activity.reload.cancel by: @anna
    STRIPE.available = 5_000

    assert_equal [by_card, partly, in_cash], list.bookings
    assert_not_includes list.bookings, owes_still
    assert_equal [11_000, 8_000, 3_000, 3_000], [list.total, list.online, list.by_hand, list.missing_at_stripe]
    STRIPE.available = 8_000
    assert_equal 0, list.missing_at_stripe
    assert_equal [@activity], Activity::RefundList.waiting.map(&:activity)

    assert_not list.confirm(by: @anna, seen: "another list")
    seen = list.mark
    assert list.confirm(by: @anna, seen:)
    assert_not list.confirm(by: @anna, seen:)
    carry_out_all
    assert_equal [2_000, 3_000, 6_000], Refund.where(reason: "activity_cancelled").pluck(:amount).sort
    assert_equal 3_000, in_cash.contact.pending_reimbursement.owed
    assert_empty Activity::RefundList.waiting
  end

  test "a receipt that comes instead of another of the same amount has to be read before it goes back" do
    booking = confirmed
    assert booking.money_came(way: "cash", received_at: Date.current, seen: booking.total, by: @anna)
    @activity.reload.cancel by: @anna
    seen = list.mark
    booking.payments.sole.tap { |cash| cash.dup.tap { it.way = "square" }.save! }.update! status: "cancelled"
    assert_equal 3_000, list.total
    assert_not list.confirm(by: @anna, seen:)
  end

  test "somebody who had given up a place after the date gets back only what they were coming for" do
    booking = paid(adults: 2)
    travel_to @activity.starts_at - 4.days
    assert booking.take_out(booking.attendees.first)
    @activity.reload.cancel by: @anna
    assert_equal 3_000, list.total
    assert list.confirm(by: @anna, seen: list.mark)
    assert_empty list.bookings
  end

  test "forty go back after one confirmation, and one that fails leaves an incident and stops nobody" do
    @activity.update! places: 60
    bookings = Array.new(40) { paid }
    @activity.reload.cancel by: @anna
    assert list.confirm(by: @anna, seen: list.mark)
    broken = bookings.fourth.payments.sole.refunds.sole
    STRIPE.refunds[broken.id] = StripeGateway::Answer.new(id: "re_broken", status: "failed", reason: "charge_for_pending_refund_disputed")
    carry_out_all

    assert_equal [39, 1], [Refund.done.count, Refund.failed.count]
    assert_equal broken, Incident.sole.record
    assert_equal 39, mails.count { it.subject.start_with? "Devolució feta" }
  end

  test "an activity is not taken up again once the money goes back" do
    paid
    @activity.reload.cancel by: @anna
    assert @activity.take_up_again
    @activity.cancel by: @anna
    list.confirm(by: @anna, seen: list.mark)
    assert_not @activity.reload.take_up_again
    assert_predicate @activity.reload, :cancelled?
  end

  private

  def list = Activity::RefundList.new(@activity.reload)

  def paid(...)
    payment = paying(...)
    stripe_says "payment_intent.succeeded", payment
    payment.payable.reload
  end
end
