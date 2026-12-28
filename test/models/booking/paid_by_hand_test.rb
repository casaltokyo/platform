require "test_helper"
require "support/paying"
require "support/sample_bookings"

class Booking::PaidByHandTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include Paying
  include SampleBookings

  setup do
    LegalText.write_missing
    @activity = activities(:chestnuts)
    @anna = members(:anna)
  end

  test "a transfer that came sends the order details once, with the day it came" do
    booking = confirmed(adults: 2)
    booking.update! way_to_pay: "transfer"
    carry_out_all
    assert_includes mails.last.text_part.body.decoded, "Banc Prova"
    assert_includes Booking.unpaid, booking

    travel_to Time.zone.local(2126, 10, 20, 9)
    assert came(booking, way: "transfer", received_at: "2126-10-18")
    assert_not came(booking, way: "transfer", received_at: "2126-10-18")
    carry_out_all

    assert_equal %i[changed_meanwhile], reasons(booking)
    assert_equal ["Inscripció confirmada: Castanyada", "Hem rebut el pagament: Castanyada"], mails.map(&:subject)
    body = mails.last.text_part.body.decoded
    ["Transferència", "el 18 d'octubre de 2126.", "PDF"].each { assert_includes body, it }
    assert_not_includes body, "Banc Prova"
    assert_equal 1, mails.last.attachments.size
    assert_equal [["transfer", booking.total, "succeeded", "done", @anna]], booking.payments.map { [it.way, it.amount, it.status, it.state, it.received_by] }
    assert_not_includes Booking.unpaid, booking
  end

  test "in Japanese the mail is in Japanese" do
    booking = confirmed(language: "ja")
    carry_out_all
    assert came(booking)
    carry_out_all
    assert_equal "お支払い確認のお知らせ：焼き栗の会", mails.last.subject
    ["お支払いを確認しました。", "現金", "PDF"].each { assert_includes mails.last.text_part.body.decoded, it }
  end

  test "somebody without an address is sent nothing" do
    booking = confirmed
    carry_out_all
    booking.update_columns email_address: nil
    assert came(booking)
    assert_empty booking.messages.money_received
  end

  test "money that comes on the day of the activity or later sends nothing" do
    booking = confirmed
    carry_out_all
    travel_to @activity.starts_at + 1.day

    assert_no_difference -> { mails.size } do
      assert came(booking, received_at: "2126-11-01")
      carry_out_all
    end
    assert_not_predicate booking.last_payment.order_details, :attached?
    assert_not booking.unpaid?
  end

  test "a mistake is undone, and what was not sent yet does not leave" do
    booking = confirmed
    carry_out_all
    assert came(booking)
    payment = booking.last_payment
    assert payment.undo_receipt
    assert_not payment.undo_receipt

    assert_no_difference(-> { mails.size }) { carry_out_all }
    assert_includes Booking.unpaid, booking
    assert came(booking)
    assert_equal %w[cancelled succeeded], booking.payments.order(:id).pluck(:status)
  end

  test "money is not written down with another total, a day that has not come, or for what is not owed" do
    booking = confirmed
    assert_not booking.money_came(way: "cash", received_at: Date.current, seen: booking.total + 1, by: @anna)
    assert_not came(booking, received_at: Date.tomorrow)
    assert_equal ["Aquesta data encara no ha arribat."], I18n.with_locale(:ca) { came(booking, received_at: Date.tomorrow) || booking.errors.map(&:message) }
    assert_not came(booking, received_at: "")
    ["card", "", nil].each do |way|
      assert_not came(booking, way:)
      assert_equal %i[way_to_pay], reasons(booking)
    end
    assert_not came(held)

    online = paying
    stripe_says "payment_intent.succeeded", online
    assert_not came(online.payable)
    assert_equal [online], Payment.money_succeeded.to_a
  end

  test "an online payment that arrives after the cash goes back" do
    payment = paying
    booking = payment.payable
    @activity.update! pay_later: %w[cash]
    pay_at_stripe payment
    assert booking.reload.confirm(way_to_pay: "cash")
    assert came(booking)

    stripe_says "payment_intent.succeeded", payment

    assert_equal ["not_expected"], payment.reload.refunds.map(&:reason)
    assert_equal ["cash", "cash"], [booking.reload.way_to_pay, booking.last_payment.way]
  end

  test "an online payment that arrives once the activity is cancelled goes back, also of whoever chose to pay later" do
    payment = paying
    booking = payment.payable
    @activity.update! pay_later: %w[cash]
    assert booking.reload.confirm(way_to_pay: "cash")
    @activity.reload.cancel by: @anna
    stripe_says "payment_intent.succeeded", payment

    assert_equal ["not_expected"], payment.reload.refunds.map(&:reason)
    assert_equal "cash", booking.reload.way_to_pay
  end

  test "an online payment goes back also when cash of the same day was written down first" do
    travel_to Time.current.noon
    booking = confirmed
    assert came(booking)
    payment = booking.payments.create!(amount: booking.total, accepts: %w[card], way: "card", status: "open", stripe_id: "pi_late", due_at: 1.hour.from_now)
    stripe_says "payment_intent.succeeded", payment

    assert_equal ["not_expected"], payment.reload.refunds.map(&:reason)
    assert_equal "cash", booking.reload.last_payment.way
  end

  test "whoever paid online another amount, which goes back, still owes the cash" do
    booking = confirmed
    payment = booking.payments.create!(amount: booking.total + 1, accepts: %w[card], way: "card", status: "open", stripe_id: "pi_other", due_at: 1.hour.from_now)
    stripe_says "payment_intent.succeeded", payment

    assert_equal ["not_expected"], payment.reload.refunds.map(&:reason)
    assert_predicate booking.reload, :unpaid?
    assert_includes Booking.unpaid, booking
  end

  test "whoever is deleted leaves what they paid, with its file and who it was, for the accounts" do
    payment = paying
    stripe_says "payment_intent.succeeded", payment
    path = payment.reload.order_details.then { it.blob.service.path_for(it.key) }
    assert_path_exists path
    travel_to @activity.ends_at + 1.day

    perform_enqueued_jobs { payment.payable.contact.destroy! }

    assert_predicate payment.reload.order_details, :attached?
    assert_path_exists path
    assert_equal [nil, "Persona Prova · persona1@example.com"], [payment.payable.label, payment.payer]
    assert_equal [3000, "succeeded"], payment.values_at(:amount, :status)
  end

  test "money of somebody whose booking is invented is invented too" do
    booking = confirmed
    booking.update_columns test_data: true
    assert came(booking)
    assert_predicate booking.last_payment, :test_data?
  end

  private

  def came(booking, way: "cash", received_at: Date.current, by: @anna) = booking.money_came(way:, received_at:, seen: booking.total, by:)
end
