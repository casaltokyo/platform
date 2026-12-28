require "test_helper"
require "support/paying"
require "support/sample_bookings"

class PaymentTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include Paying
  include SampleBookings

  LOST = ApplicationGateway::Unavailable.new("Stripe: APIConnectionError")
  REFUSED = StripeGateway::Rejected.new("Stripe: InvalidRequestError 400 amount_too_small")

  setup do
    LegalText.write_missing
    @activity = activities(:chestnuts)
  end

  test "only what Stripe says confirms the booking, once, also when it says it twice" do
    booking = ready_to_pay(adults: 2)
    payment = booking.begin_payment("card")
    payment.start
    pay_at_stripe payment
    assert_equal ["held", "open"], [booking.reload.state, payment.reload.status]

    2.times { stripe_says "payment_intent.succeeded", payment, id: "evt_#{it}" }
    stripe_says "payment_intent.succeeded", payment, id: "evt_1"

    assert_equal ["confirmed", "online"], booking.reload.values_at(:state, :way_to_pay)
    assert_equal ["succeeded", "done"], payment.reload.values_at(:status, :state)
    assert payment.received_at
    assert_equal 1, mails.size
    assert_match(/Pagat: 6\.000 ¥/, mails.sole.text_part.body.decoded)
    assert_empty Refund.all
    assert_equal %w[done], WebhookEvent.distinct.pluck(:state)
  end

  test "Stripe gets the amount and the number of our row, and each payment asks once" do
    payment = paying(adults: 1, minors: 1)

    assert_equal [{call: :start, payment: payment.id, amount: payment.amount, accepts: %w[card paypay]}], STRIPE.sent
  end

  test "whoever tries again, or in another way, pays the same payment" do
    booking = ready_to_pay
    secrets = %w[card paypay apple_pay].map { booking.begin_payment(it).start }

    assert_equal 1, secrets.uniq.size
    assert_equal "apple_pay", Payment.sole.way
  end

  test "the places are kept while Stripe has not answered, and given back in time although it never does" do
    @activity.update! places: 1
    booking = ready_to_pay
    payment = booking.begin_payment("card")
    STRIPE.lose_answers
    assert_raises(ApplicationGateway::Unavailable) { payment.start }
    assert_equal "starting", payment.reload.status

    travel 29.minutes
    look_for_unfinished_work
    assert_equal ["held", "starting", "pending"], [booking.reload.state, *payment.reload.values_at(:status, :state)]
    assert_not self.booking.take_places

    travel 2.minutes
    look_for_unfinished_work
    assert_equal ["lapsed", "cancelled"], [booking.reload.state, payment.reload.status]
    assert_equal [payment.id], asked(:start).pluck(:payment)
  end

  test "an answer of Stripe that comes when the payment is over lets nobody pay it" do
    payment = ready_to_pay.begin_payment("card")
    travel 33.minutes
    look_for_unfinished_work
    assert_equal "cancelled", Payment.sole.status

    assert_raises(ApplicationGateway::Unavailable) { payment.start }
  end

  test "a payment that opens while its end is being written stays until Stripe has ended it" do
    payment = ready_to_pay.begin_payment("card")
    travel 31.minutes
    payment.end_now
    assert payment.claim
    Payment.find(payment.id).start

    assert_raises(ApplicationGateway::Unavailable) { payment.send(:work_and_finish) }
    assert_equal ["open", "in_progress"], Payment.sole.values_at(:status, :state)
    assert_equal "held", payment.payable.reload.state
  end

  test "whoever starts again while the money arrives is not told that nothing was charged" do
    payment = paying
    stale = Payment.find(payment.id)
    stripe_says "payment_intent.succeeded", payment

    assert_equal "#{payment.stripe_id}_secret", stale.start
    assert_equal "succeeded", payment.reload.status
  end

  test "whoever chooses to pay later ends the payment that was begun" do
    payment = paying
    @activity.reload.update! pay_later: %w[cash]
    assert payment.payable.reload.confirm(way_to_pay: "cash")
    carry_out_all

    assert_equal ["cancelled", "canceled"], [payment.reload.status, STRIPE.intents.each_value.sole.status]
    assert_equal "confirmed", payment.payable.reload.state
  end

  test "of two payments that go through for one booking, the second goes back" do
    first = paying
    first.update! status: "cancelled", state: "done"
    second = first.payable.reload.begin_payment("card").tap(&:start)
    [second, first].each { stripe_says "payment_intent.succeeded", it }

    assert_equal [[], [3000]], [second, first].map { |payment| payment.reload.refunds.map(&:amount) }
    assert_equal ["confirmed", second], [first.payable.reload.state, first.payable.last_payment]
  end

  test "a hold without a payment ends at once, and asks Stripe nothing" do
    booking = ready_to_pay
    travel 31.minutes
    look_for_unfinished_work

    assert_equal "lapsed", booking.reload.state
    assert_empty STRIPE.sent
  end

  test "a payment that Stripe cannot stop keeps the places, and one that went through confirms them" do
    booking = paying.payable
    intent = STRIPE.intents.each_value.sole
    STRIPE.intents[intent.id] = intent.with(status: "processing")
    travel 31.minutes
    look_for_unfinished_work
    assert_equal ["held", "open"], [booking.reload.state, Payment.sole.status]

    pay_at_stripe Payment.sole
    travel 2.minutes
    look_for_unfinished_work
    assert_equal ["confirmed", "succeeded"], [booking.reload.state, Payment.sole.status]
  end

  test "a payment that nobody can end leaves an incident, and the places stay" do
    booking = paying.payable
    STRIPE.fail_with ApplicationGateway::Refused.new("Stripe: AuthenticationError 401")
    travel 31.minutes
    look_for_unfinished_work

    assert_equal ["held", "failed"], [booking.reload.state, Payment.sole.state]
    assert_equal "payment", Incident.sole.kind

    STRIPE.fail_with nil
    Payment.sole.try_again
    carry_out_all
    assert_equal ["lapsed", "cancelled"], [booking.reload.state, Payment.sole.status]
  end

  test "the incident of a payment that nobody could end closes when it goes through" do
    payment = paying
    STRIPE.fail_with ApplicationGateway::Refused.new("Stripe: AuthenticationError 401")
    travel 31.minutes
    look_for_unfinished_work
    assert_nil Incident.sole.closed_at

    STRIPE.fail_with nil
    stripe_says "payment_intent.succeeded", payment
    assert_equal "confirmed", payment.payable.reload.state
    assert Incident.sole.closed_at
  end

  test "what bin/rails payments:try pays has no row, and leaves nothing for the board" do
    WebhookEvent.receive source: "stripe", outside_id: "evt_1", payload: {id: "evt_1", type: "payment_intent.succeeded", data: {object: {id: "pi_1", metadata: {payment: "#{StripeWebhook::TRIAL}1"}}}}.to_json
    carry_out_all

    assert_equal "done", WebhookEvent.sole.state
  end

  test "what Stripe refuses to begin is over at once, and another can begin" do
    booking = ready_to_pay
    payment = booking.begin_payment("card")
    STRIPE.fail_with REFUSED
    assert_raises(StripeGateway::Rejected) { payment.start }
    assert_equal ["held", "cancelled"], [booking.reload.state, payment.reload.status]

    STRIPE.fail_with nil
    assert booking.begin_payment("card").start
    assert_equal 2, Payment.count
  end

  test "an offer goes on after a payment that was not finished, while it is open" do
    @activity.update! places: 1
    first = held
    booking = waiting
    first.cancel
    assert booking.reload.accept
    assert booking.go_to_pay(seen: booking.total)
    booking.begin_payment("card").start
    offer_ends_at = booking.reload.offer_ends_at

    travel 31.minutes
    look_for_unfinished_work
    assert_equal ["offered", offer_ends_at], booking.reload.values_at(:state, :offer_ends_at)
    assert_equal offer_ends_at, booking.hold.ends_at
    assert_equal "cancelled", Payment.sole.status
  end

  test "money that comes too late takes a place that is free, and else goes back with a mail and a notice" do
    @activity.update! places: 2
    bookings = Array.new(2) { paying.payable }
    travel 31.minutes
    STRIPE.intents.clear
    look_for_unfinished_work
    assert_equal %w[lapsed lapsed], bookings.map { it.reload.state }

    held
    Fake::PostmarkGateway.reset
    bookings.each { |booking| stripe_says "payment_intent.succeeded", booking.payments.sole }
    assert_equal %w[confirmed lapsed], bookings.map { it.reload.state }

    late = bookings.last.payments.sole
    assert_equal ["places_full", 3000, "done"], late.refunds.sole.values_at(:reason, :amount, :state)
    assert late.refunds.sole.refunded_at
    assert_equal [late], BoardNotice.where(kind: "payment_returned").map(&:subject)
    words = mails.find { it.to == [bookings.last.email_address] }.text_part.body.decoded
    assert_includes words.squish, "No queden places. Us ho tornem per la mateixa targeta. Inscripció, Castanyada, Adult (18+) × 1. Import, 3.000 ¥. Data, #{I18n.l Date.current, format: :long, locale: :ca}."
    assert_no_match(/[\[\]]/, words)
  end

  test "money for an activity that was cancelled goes back, and the mail does not speak of places" do
    payment = paying
    @activity.reload.cancel by: members(:anna)
    assert_equal "cancelled", payment.payable.reload.state
    stripe_says "payment_intent.succeeded", payment

    assert_equal "not_expected", payment.reload.refunds.sole.reason
    assert_equal ["Et tornem un pagament: Castanyada", "Devolució feta: Castanyada"], mails.map(&:subject)
    words = mails.first.text_part.body.decoded
    assert_no_match(/No queden places/, words)
    assert_match(/3\.000 ¥/, words)
  end

  test "a booking that is given up while it is being paid ends the payment too" do
    payment = paying
    assert payment.payable.cancel
    carry_out_all

    assert_equal ["cancelled", "canceled"], [payment.reload.status, STRIPE.intents.each_value.sole.status]
  end

  test "whoever pays online after choosing cash has paid, and learns it" do
    booking = paying.payable
    @activity.reload.update! pay_later: %w[cash]
    assert booking.reload.confirm(way_to_pay: "cash")
    stripe_says "payment_intent.succeeded", Payment.sole

    assert_equal ["confirmed", "online"], booking.reload.values_at(:state, :way_to_pay)
    assert_empty Refund.all
    assert_equal 2, mails.size
  end

  test "whoever starts again with other numbers does not lose the money of the first ones" do
    payment = paying(browser: "one")
    held adults: 2, browser: "one"
    assert_equal "cancelled", payment.payable.reload.state
    stripe_says "payment_intent.succeeded", payment

    assert_equal [payment.amount], payment.refunds.map(&:amount)
  end

  test "whoever starts again after the half hour, while the first one is still being paid, pays once" do
    first = paying(browser: "one")
    travel 31.minutes
    second = held(browser: "one")
    assert_equal "cancelled", first.payable.reload.state
    stripe_says "payment_intent.succeeded", first
    stripe_says "payment_intent.succeeded", second.reload.tap { |booking| booking.go_to_pay(seen: booking.total) }.begin_payment("card").tap(&:start)

    assert_equal ["confirmed", [first]], [second.reload.state, Refund.all.map(&:payment)]
  end

  test "a way that is switched off meanwhile is refused, and the other one still pays" do
    booking = paying.payable
    parts(:card_payments).switch_off
    assert_not booking.reload.begin_payment("card")
    assert_equal %i[way_to_pay], reasons(booking)
    assert booking.begin_payment("paypay").start
  end

  test "money for a booking that is worth something else by now goes back, and does not count as paid" do
    booking = paying(adults: 2).payable
    @activity.reload.update! pay_later: %w[cash]
    assert booking.reload.confirm(way_to_pay: "cash")
    assert booking.take_out(booking.attendees.first)
    stripe_says "payment_intent.succeeded", Payment.sole

    assert_equal ["confirmed", "cash", nil], [*booking.reload.values_at(:state, :way_to_pay), booking.last_payment]
    assert_equal 6000, Payment.sole.refunded
  end

  test "five cards that are refused end the payment, and no sixth is asked" do
    payment = paying
    4.times { refuse_card payment }
    assert_equal ["open", 4], payment.reload.values_at(:status, :refused_cards)

    stripe_says "payment_intent.payment_failed", payment, last_payment_error: {payment_method: {type: "paypay"}}
    assert_equal 4, payment.reload.refused_cards

    refuse_card payment
    assert_equal "cancelled", payment.reload.status
    booking = payment.payable.reload
    assert_equal "held", booking.state
    assert_not booking.begin_payment("card")
    assert_equal %i[too_many_cards], reasons(booking)
  end

  test "a refund whose answer was lost is asked for, and not made again" do
    payment = paying
    @activity.reload.cancel by: members(:anna)
    STRIPE.lose_answers
    stripe_says "payment_intent.succeeded", payment
    assert_equal ["pending", nil], payment.refunds.sole.values_at(:state, :refunded_at)

    STRIPE.lose_answers nil
    travel 2.minutes
    look_for_unfinished_work
    assert_equal "done", payment.refunds.sole.state
    assert_equal 1, STRIPE.refunds.size
  end

  test "a refund that waits for money leaves an incident, and is done when there is some" do
    payment = paying
    @activity.reload.cancel by: members(:anna)
    STRIPE.status_of_refunds = "pending"
    stripe_says "payment_intent.succeeded", payment
    4.times do
      travel 20.minutes
      look_for_unfinished_work
    end

    refund = payment.refunds.sole
    assert_equal ["pending", nil], refund.values_at(:state, :refunded_at)
    assert_equal ["refund", nil], Incident.sole.values_at(:kind, :closed_at)

    STRIPE.refunds.transform_values! { it.with(status: "succeeded") }
    travel 1.day
    look_for_unfinished_work
    assert refund.reload.refunded_at
    assert Incident.sole.closed_at
    assert_equal 1, STRIPE.refunds.size
  end

  test "a refund that the bank of the person has claimed already leaves an incident at once, and nobody pays it twice" do
    payment = paying
    @activity.reload.cancel by: members(:anna)
    STRIPE.status_of_refunds = "failed"
    STRIPE.reason_of_refunds = "charge_for_pending_refund_disputed"
    stripe_says "payment_intent.succeeded", payment

    assert_equal ["failed", nil], payment.refunds.sole.values_at(:state, :refunded_at)
    assert_equal "refund", Incident.sole.kind
    assert_nil payment.refunds.sole.reimbursement
  end

  test "no more goes back than was paid" do
    payment = paying
    assert_not payment.refunds.new(amount: 1, reason: "not_expected").valid?
    stripe_says "payment_intent.succeeded", payment
    payment.reload.refunds.create! amount: payment.amount - 1, reason: "not_expected"

    assert_not payment.refunds.new(amount: 2, reason: "not_expected").valid?
    assert payment.refunds.new(amount: 1, reason: "not_expected").valid?
  end

  test "the fee is kept when Stripe has counted it, and how it was paid in truth" do
    payment = paying
    STRIPE.fee = nil
    STRIPE.way = "google_pay"
    stripe_says "payment_intent.succeeded", payment
    assert_equal [nil, "pending"], payment.fee.values_at(:amount, :state)
    assert_equal "google_pay", payment.reload.way

    STRIPE.fee = 108
    travel 2.minutes
    look_for_unfinished_work
    assert_equal 108, payment.reload.fee.amount
  end

  test "each way is offered for what it takes, and when its part is on" do
    assert_equal [[], %w[card paypay], %w[card paypay], %w[card]], [49, 50, 1_000_000, 1_000_001].map { Payment.kinds_for it }

    parts(:card_payments).switch_off
    assert_equal %w[paypay], Payment.kinds_for(3000)
    booking = ready_to_pay
    assert_not booking.begin_payment("card")
    assert_equal %i[way_to_pay], reasons(booking)
    assert booking.begin_payment("paypay")
  end

  test "without the online ways people pay later, and nobody can go to pay" do
    only_paid_later
    booking = held

    assert_equal %w[cash], booking.ways_on_offer
    assert_not booking.go_to_pay(seen: booking.total)
    assert_equal %i[way_to_pay], reasons(booking)
  end

  test "nobody goes to pay another total, nor without agreeing to the mail, nor too late" do
    booking = held
    assert_not booking.go_to_pay(seen: 1)
    assert_equal %i[other_total], reasons(booking)

    booking.update_columns agreed_to_mail: false
    assert_not booking.begin_payment("card")
    assert_equal %i[mail_not_accepted], reasons(booking)

    travel 31.minutes
    assert_not booking.go_to_pay(seen: booking.total)
    assert_not booking.begin_payment("card")
    assert_equal %i[too_late], reasons(booking)
  end

  test "nobody pays while the sentence about the mail is withdrawn" do
    booking = held
    booking.update_columns agreed_to_mail: false
    legal_texts(:confirmation_by_email).editions.update_all state: "draft"

    assert_not booking.go_to_pay(seen: booking.total)
    assert_equal %i[closed], reasons(booking)
    assert_not booking.begin_payment("card")
    assert_equal %i[closed], reasons(booking)
    assert_not booking.ready_to_pay?
  end

  test "what is being paid cannot change" do
    booking = paying(adults: 2).payable.reload

    assert_not booking.take_out(booking.attendees.first)
    assert_equal %i[changed_meanwhile], reasons(booking)
  end

  test "all that was paid with invented money says so" do
    booking = paying(aprons: 1).payable.reload
    stripe_says "payment_intent.succeeded", Payment.sole

    assert [booking.reload, *booking.attendees, *booking.products, *booking.payments, Payment::Fee.sole].all?(&:test_data)
  end

  test "whoever waits is offered a place as soon as it can be paid online" do
    @activity.update! places: 1
    first = confirmed
    in_line = waiting
    only_paid_later
    @activity.reload.update! pay_later: []
    first.cancel
    assert_equal "waiting", in_line.reload.state

    parts(:paypay).reload.switch_on
    assert_equal "offered", in_line.reload.state
  end
end
