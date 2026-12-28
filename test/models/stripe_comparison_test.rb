require "test_helper"
require "support/donating"
require "support/paying"
require "support/sample_bookings"

class StripeComparisonTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include Donating
  include Paying
  include SampleBookings

  setup do
    LegalText.write_missing
    @payment = paying.tap { stripe_says "payment_intent.succeeded", it }.reload
  end

  test "equal days have no difference, and say how much was compared" do
    refund = give_back 1_000

    assert_equal [[], 1, 1], compared.then { [it.differences, it.payment_count, it.refund_count] }
    assert_equal @payment.received_at.beginning_of_day - 1.hour, asked(:movements).sole[:from]
    assert_equal refund.refunded_at, STRIPE.movements.last.at
  end

  test "a fee that is one yen more, and one that nobody has told us" do
    at_stripe STRIPE.of_payment(@payment).with(fee: 109)
    assert_equal [[:fee, @payment, 108, 109]], differences

    @payment.fee.destroy!
    assert_equal [[:fee, @payment, nil, 109]], differences
  end

  test "another amount of a payment or of a refund, and a refund that costs something" do
    refund = give_back 1_000
    at_stripe STRIPE.of_payment(@payment).with(amount: 3_001), STRIPE.of_refund(refund).with(amount: -999, fee: 5)

    assert_equal [[:fee, refund, 0, 5], [:payment_amount, @payment, 3_000, 3_001], [:refund_amount, refund, 1_000, 999]], differences.sort_by(&:first)
  end

  test "what only one side has" do
    refund = give_back 1_000
    at_stripe
    assert_equal [[:payment_missing_at_stripe, @payment, 3_000, nil], [:refund_missing_at_stripe, refund, 1_000, nil]], differences

    at_stripe STRIPE.of_payment(@payment), STRIPE.of_refund(refund), movement(:payment, "pi_other", 500), movement(:refund, "re_other", -200)
    assert_equal [[:payment_missing_here, nil, nil, 500], [:refund_missing_here, nil, nil, 200]], differences
  end

  test "a payment that is not paid here is missing here, with its row" do
    at_stripe STRIPE.of_payment(@payment)
    @payment.update_columns status: "cancelled"

    assert_equal [[:payment_missing_here, @payment, nil, 3_000]], differences
  end

  test "a refund that failed is no refund at Stripe" do
    refund = give_back 1_000
    at_stripe STRIPE.of_payment(@payment), STRIPE.of_refund(refund).with(undone: true)
    assert_equal [[:refund_missing_at_stripe, refund, 1_000, nil]], differences

    refund.update_columns by_hand: true
    assert_empty differences

    at_stripe STRIPE.of_payment(@payment), STRIPE.of_refund(refund)
    assert_equal [[:refund_missing_here, refund, nil, 1_000]], differences
  end

  test "a refund that Stripe has made and our row does not know is missing here" do
    refund = give_back 1_000
    refund.update_columns refunded_at: nil, state: "failed"
    at_stripe STRIPE.of_payment(@payment), STRIPE.of_refund(refund).with(at: Time.current)

    assert_equal [[:refund_missing_here, refund, nil, 1_000]], differences
  end

  test "a refund of another month that failed in these days is told until our row knows it" do
    refund = give_back 1_000
    refund.update_columns refunded_at: 1.month.ago, created_at: 1.month.ago
    at_stripe STRIPE.of_payment(@payment), STRIPE.of_refund(refund).with(amount: 1_000, at: Time.current, undone: true)
    assert_equal [[:refund_missing_at_stripe, refund, 1_000, nil]], differences

    refund.update_columns refunded_at: nil
    assert_empty differences
  end

  test "both sides can have another day for the same money" do
    refund = give_back 1_000
    refund.update_columns created_at: 10.days.ago
    at_stripe STRIPE.of_payment(@payment), STRIPE.of_refund(refund).with(at: 9.days.ago)
    assert_empty differences

    @payment.update_columns received_at: 3.days.ago
    assert_empty differences
  end

  test "what Stripe moved for something else is told, and only that of these days" do
    dispute = StripeGateway::Movement.new(id: "txn_dispute", kind: :other, about: nil, amount: -3_000, fee: 1_500, at: Time.current, undone: false)
    at_stripe STRIPE.of_payment(@payment), dispute, dispute.with(id: "txn_before", at: Time.current.beginning_of_day - 1.minute)

    assert_equal [[:other, nil, nil, -4_500]], differences
  end

  test "money by hand and that of other keys is not compared" do
    @payment.update_columns test_data: false
    at_stripe
    assert_empty differences

    assert confirmed.money_came(way: "cash", received_at: Time.current, seen: 3_000, by: members(:anna))
    assert_empty differences
  end

  test "a donation is compared like any other payment" do
    gift = donated(5_000).payments.sole
    at_stripe STRIPE.of_payment(@payment), STRIPE.of_payment(gift).with(amount: 4_999)

    assert_equal [[:payment_amount, gift, 5_000, 4_999]], differences
  end

  test "it can be asked for a year at most, in order" do
    day = Date.new(2026, 1, 1)
    assert_predicate StripeComparison.new(day, day), :askable?
    assert_predicate StripeComparison.new(day, day + 365), :askable?
    [[day, day + 366], [day, day - 1], [nil, day], [day, nil]].each { |from, to| assert_not_predicate StripeComparison.new(from, to), :askable? }
  end

  private

  def compared = StripeComparison.new(Date.current, Date.current)
  def differences = compared.differences.map { [it.kind, it.record, it.here, it.at_stripe] }
  def at_stripe(*movements) = STRIPE.movements = movements
  def movement(kind, about, amount) = STRIPE.movement(kind:, about:, amount:, fee: 0, at: Time.current)

  def give_back(amount)
    @payment.return_money "requested", amount: amount
    carry_out_all
    @payment.refunds.sole.reload.tap { assert it.refunded_at }
  end
end
