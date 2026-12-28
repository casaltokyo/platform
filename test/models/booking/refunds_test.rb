require "test_helper"
require "support/paying"
require "support/sample_bookings"

class Booking::RefundsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include Paying
  include SampleBookings

  setup do
    LegalText.write_missing
    @activity = activities(:chestnuts)
    @anna = members(:anna)
  end

  test "whoever cancels eight days before gets everything back at once, and is told when it is done" do
    booking = paid(adults: 2)
    travel_to @activity.starts_at - 8.days
    STRIPE.status_of_refunds = "pending"
    assert booking.cancel
    carry_out_all
    refund = booking.payments.sole.refunds.sole
    assert_equal ["cancelled", 6000, nil], refund.values_at(:reason, :amount, :refunded_at)
    assert_equal "Inscripció cancel·lada: Castanyada", mails.last.subject
    assert_includes mails.last.text_part.body.decoded, "Et tornem 6.000 ¥. T'avisarem per correu quan la devolució estigui feta."

    STRIPE.refunds.clear
    STRIPE.status_of_refunds = "succeeded"
    travel 1.hour
    look_for_unfinished_work
    carry_out_all
    assert refund.reload.refunded_at
    assert_equal "Devolució feta: Castanyada", mails.last.subject
    ["per la mateixa targeta", "6.000 ¥"].each { assert_includes mails.last.text_part.body.decoded, it }
    assert_empty booking.refund_requests
  end

  test "whoever cancels four days before gets nothing back without asking" do
    booking = paid
    travel_to @activity.starts_at - 4.days
    assert booking.cancel(reason: " ")
    carry_out_all
    assert_empty Refund.all
    assert_empty RefundRequest.all
    assert_no_match(/Et tornem/, mails.last.text_part.body.decoded)
  end

  test "who asks after the date gets all of it when a member says so, once" do
    request = asked_for(paid)
    assert_equal ["waiting", 3000, "Estic malalta", false], request.values_at(:state, :amount, :reason, :moved)
    assert_equal [request], BoardNotice.where(kind: "refund_request").map(&:subject)
    assert_includes mails.last.text_part.body.decoded, "Hem rebut la teva petició perquè et tornem 3.000 ¥."
    assert_empty Refund.all

    assert request.grant_all(by: @anna)
    [-> { request.grant_all(by: @anna) }, -> { request.turn_down(by: @anna, answer: "No") }, -> { request.grant_part(1, by: @anna, answer: "No") }].each do |again|
      assert_not again.call
      assert_equal %i[answered_already], reasons(request)
    end
    carry_out_all

    assert_equal [["requested", 3000, @anna]], Refund.all.map { [it.reason, it.amount, it.decided_by] }
    assert_equal ["granted", @anna], request.reload.then { [it.state, it.answered_by] }
    assert_equal "Devolució feta: Castanyada", mails.last.subject
  end

  test "a member gives a part or nothing, always with a reason that the person reads" do
    part, nothing = asked_for(paid(adults: 2)), asked_for(paid)
    {[0, "x"] => :part, [6000, "x"] => :part, [3500, " "] => :no_answer}.each do |(amount, answer), reason|
      assert_not part.grant_part(amount, by: @anna, answer:)
      assert_equal [reason], reasons(part)
      assert_predicate part.reload, :waiting?
    end
    assert_not nothing.turn_down(by: @anna, answer: "")
    assert_predicate nothing.reload, :waiting?

    assert part.grant_part(3500, by: @anna, answer: "El menjar ja estava comprat.")
    carry_out_all
    assert_equal 3500, STRIPE.sent.last[:amount]
    assert_includes mails.last.text_part.body.decoded, "3.500 ¥"
    assert_includes mails.last.html_part.body.decoded, "El menjar ja estava comprat."

    assert nothing.turn_down(by: @anna, answer: "Ho vam pagar tot.")
    carry_out_all
    assert_equal "Resposta a la teva petició de devolució: Castanyada", mails.last.subject
    assert_includes mails.last.text_part.body.decoded, "Ho vam pagar tot."
    assert_equal 1, Refund.count
  end

  test "a request gets no more than what a member has not given back already" do
    some, all = asked_for(paid), asked_for(paid)
    given_back(some.payment, amount: 1000)
    given_back(all.payment)
    assert_not some.reload.grant_part(2500, by: @anna, answer: "x")
    assert_equal %i[part], reasons(some)
    [some, all].each { assert it.reload.grant_all(by: @anna) }
    assert_equal [3000, 3000], [some, all].map { it.payment.reload.refunded }
    assert_equal 3, Refund.count
  end

  test "a reason of the longest is kept, also with the two characters of each line that a browser sends" do
    booking = paid
    travel_to @activity.starts_at - 4.days
    lines = (["línia"] * 160).join("\r\n") + "a" * 41
    assert_equal Refund::LONGEST_NOTE, lines.gsub("\r\n", "\n").size
    assert booking.cancel(reason: lines)
    assert booking.refund_requests.sole.turn_down(by: @anna, answer: lines)
    assert_predicate given_back(booking.payments.sole, amount: 1, note: lines), :persisted?
  end

  test "cash of somebody who was deleted goes to nobody, and stops nobody else's money" do
    in_cash, late = Array.new(2) { confirmed.tap { |booking| booking.money_came(way: "cash", received_at: Date.current, seen: booking.total, by: @anna) }.reload }
    by_card = paid
    request = asked_for(late)
    @activity.reload.cancel by: @anna
    travel_to @activity.ends_at + 1.day
    [in_cash, late].each { it.reload.contact.destroy! }

    list = Activity::RefundList.new(@activity.reload)
    assert_equal [by_card], list.bookings
    assert list.confirm(by: @anna, seen: list.mark)
    assert request.reload.grant_all(by: @anna)
    assert_equal [by_card.payments.sole], Refund.all.map(&:payment)
    assert_not_predicate given_back(in_cash.payments.sole), :persisted?
  end

  test "money of a receipt that was undone goes back to nobody" do
    booking = confirmed.tap { |booking| booking.money_came(way: "transfer", received_at: Date.current, seen: booking.total, by: @anna) }.reload
    request = asked_for(booking)
    payment = booking.payments.sole
    assert_not payment.undo_receipt
    assert_equal 3000, request.reload.to_give

    assert request.turn_down(by: @anna, answer: "No ens consta cap pagament.")
    assert payment.undo_receipt
    assert_not_predicate given_back(payment, seen: 0, amount: 3000), :persisted?
    assert_empty Refund.all
  end

  test "a receipt noted by mistake can be undone after telling so to whoever has a right to all of it" do
    booking = confirmed.tap { |booking| booking.money_came(way: "transfer", received_at: Date.current, seen: booking.total, by: @anna) }.reload
    request = asked_for(booking)
    request.update! moved: true
    payment = booking.payments.sole
    assert_not payment.undo_receipt
    assert_not request.grant_part(1000, by: @anna, answer: "Una part.")
    assert request.turn_down(by: @anna, answer: "No ens consta cap pagament.")
    assert payment.undo_receipt
    assert_empty Refund.all
  end

  test "a failure that Stripe tells while its first answer is being written down is heard later" do
    refund = given_back(paid.payments.sole)
    refund.claim
    assert_raises(ApplicationGateway::Unavailable) { refund.reload.heard_from_stripe "failed" }
    assert_nothing_raised { refund.reload.heard_from_stripe "succeeded" }
    assert_equal "in_progress", refund.reload.state
  end

  test "a refund is still made, and can still fail, after the person and what was written of them are gone" do
    booking = paid
    refund = given_back(booking.payments.sole)
    travel_to @activity.ends_at + 1.day
    booking.reload.contact.destroy!
    assert_nil refund.reload.note
    carry_out_all
    assert_equal "done", refund.reload.state
    assert_predicate refund, :refunded_at?
    stripe_says_of refund, "refund.failed", status: "failed", failure_reason: "expired_or_canceled_card"
    carry_out_all
    assert_equal [false, nil, "failed"], refund.reload.values_at(:by_hand, :refunded_at, :state)
  end

  test "after a change of the day or the place, everything goes back also after the date, without a reason" do
    [{starts_at: @activity.starts_at + 1.hour}, {venue: venues(:hall).dup.tap { it.update! name_ca: "Un altre", name_ja: "別の会場" }}].each do |change|
      @activity.reload.update_columns moved_at: nil
      booking = paid
      travel_to @activity.reload.starts_at - 4.days
      @activity.update!(**change)
      assert_predicate booking.reload, :moved?
      assert booking.cancel
      request = booking.refund_requests.sole
      assert_predicate request, :moved?

      assert_not request.turn_down(by: @anna, answer: "No")
      assert_not request.grant_part(1, by: @anna, answer: "No")
      assert request.reload.grant_all(by: @anna)
      assert_equal 3000, booking.payments.sole.refunds.sole.amount
      travel_back
    end
    travel_to @activity.reload.starts_at - 84.hours
    given_up = confirmed
    assert given_up.cancel
    travel 1.hour
    @activity.update! starts_at: @activity.starts_at + 1.hour
    assert_not_predicate given_up.reload, :moved?
    assert came_after_all(given_up, amount: 3000)
    assert_empty given_up.payments.sole.refunds

    later = paid
    @activity.update! places: 30
    assert_not_predicate later.reload, :moved?

    @activity.update_columns announced_at: nil, moved_at: nil
    @activity.update! starts_at: @activity.starts_at + 1.hour
    assert_nil @activity.moved_at
  end

  test "taking out some gives back what was paid for them, and nothing for whoever came free" do
    rates(:chestnuts_minor).update! price: 0
    booking = paid(adults: 2, minors: 1, aprons: 1)
    rates(:chestnuts_adult).update! price: 9_000
    child, apron, adult = booking.attendees.find { it.category == "minor" }, booking.products.sole, booking.attendees.find { it.category == "adult" }

    assert booking.reload.take_out(child)
    assert_empty Refund.all
    assert booking.take_out(apron)
    assert_equal [1200], Refund.pluck(:amount)
    assert_equal ["confirmed", 2], [booking.state, booking.pieces.size]
    assert booking.take_out(adult)
    assert_equal [1200, 3000], Refund.order(:id).pluck(:amount)
    assert booking.cancel
    assert_equal 7200, booking.payments.sole.refunded
  end

  test "never more goes back than what is left after a member gave back a part" do
    booking = paid(adults: 2)
    payment = booking.payments.sole
    assert_predicate given_back(payment, amount: 5000), :persisted?
    assert booking.reload.cancel
    assert_equal 6000, payment.reload.refunded
  end

  test "a place that a member may have given back already is not given back again without asking" do
    booking = paid(adults: 2)
    payment = booking.payments.sole
    given_back payment, amount: 3000, reason: "other"
    assert booking.reload.take_out(booking.attendees.first)
    assert_equal 3000, payment.reload.refunded
    request = booking.refund_requests.sole
    assert request.turn_down(by: @anna, answer: "Ja te'ls vam tornar.")

    assert booking.reload.cancel
    assert_equal 6000, payment.reload.refunded
  end

  test "after a change of the day, a member can still say that a place was given back already" do
    booking = paid(adults: 2)
    given_back booking.payments.sole, amount: 3000, reason: "other"
    travel_to @activity.starts_at - 4.days
    @activity.update! starts_at: @activity.starts_at + 1.hour
    assert booking.reload.take_out(booking.attendees.first)
    request = booking.refund_requests.sole
    assert_predicate request, :moved?
    assert request.turn_down(by: @anna, answer: "Ja te'ls vam tornar.")
  end

  test "a receipt noted by mistake is undone with what was going to be given back of it, until that was sent" do
    {"cash" => 0, "square" => 1}.each do |way, tasks|
      booking = confirmed.tap { |booking| assert booking.money_came(way:, received_at: Date.current, seen: booking.total, by: @anna) }.reload
      payment = booking.payments.sole
      assert booking.cancel
      assert_equal [1, tasks], [payment.reload.refunds.size, Task.where(kind: "square_refund").count]

      assert payment.undo_receipt
      assert_empty Refund.all
      assert_empty Task.where(kind: "square_refund")
      assert_nil booking.contact.reload.pending_reimbursement
      carry_out_all
      assert_equal "Inscripció cancel·lada: Castanyada", mails.last.subject
      assert_not_includes mails.last.text_part.body.decoded, "Et tornem"
    end
    assert_not_includes mails.map(&:subject), "Com vols rebre els diners?: Castanyada"

    sent = confirmed.tap { |booking| booking.money_came(way: "cash", received_at: Date.current, seen: booking.total, by: @anna) }.reload
    sent.cancel
    pending = sent.contact.pending_reimbursement
    assert pending.pay(seen: pending.mark, paid_by: @anna, paid_on: Date.current, payment_method: "cash")
    assert_not sent.payments.sole.undo_receipt
    assert_predicate sent.payments.sole, :money_succeeded?
    carry_out_all
    assert_not_includes mails.map(&:subject), "Com vols rebre els diners?: Castanyada"
    assert_equal "Devolució feta: Castanyada", mails.last.subject
  end

  test "money that comes after somebody cancelled goes back to whoever did it in time, and else a member decides" do
    in_time, late = confirmed(adults: 2), confirmed
    travel_to(@activity.starts_at - 20.days) { assert in_time.cancel }
    travel_to(@activity.starts_at - 4.days) { assert late.cancel }
    travel_to @activity.starts_at - 3.days
    assert_equal [in_time, late].to_set, Booking.given_up_unpaid.to_set
    [0, ""].each { assert_not came_after_all(in_time, amount: it) }

    [in_time, late].each { assert came_after_all(it, amount: 6000) }
    assert_not came_after_all(in_time, amount: 6000)
    assert_empty Booking.given_up_unpaid
    assert_equal [[6000, "cancelled"]], Refund.all.map { [it.amount, it.reason] }
    assert_equal 6000, in_time.contact.pending_reimbursement.owed
    assert_equal 6000, late.reload.last_payment.left
    assert_empty late.messages.money_received
    carry_out_all
    assert_empty mails.select { it.subject.start_with? "Hem rebut el pagament" }
    assert_equal 1, mails.count { it.subject.start_with? "Com vols rebre" }
  end

  test "somebody who had sent the money of two before taking one out has all of it noted, and never less than the total" do
    booking = confirmed(adults: 2)
    assert booking.take_out(booking.attendees.first)
    assert_not came_after_all(booking, amount: 2999)
    assert came_after_all(booking, amount: 6000)
    assert_equal [6000, 3000], [booking.last_payment.left, booking.total]
    assert_not_predicate booking, :unpaid?
  end

  test "cash and transfers go back through the reimbursements, and the person is asked how, and told when it was sent" do
    booking = confirmed
    assert booking.money_came(way: "cash", received_at: Date.current, seen: booking.total, by: @anna)
    assert booking.cancel
    carry_out_all

    refund = Refund.sole
    pending = booking.contact.pending_reimbursement
    assert_equal [[refund], 3000], [pending.items, pending.owed]
    assert_empty STRIPE.sent.select { it[:call] == :refund }
    assert_includes mails.last(2).map(&:subject), "Com vols rebre els diners?: Castanyada"

    assert_difference -> { mails.size } do
      assert pending.pay(seen: pending.mark, paid_by: @anna, paid_on: Date.current, payment_method: "transfer")
      carry_out_all
    end
    assert_equal "Devolució feta: Castanyada", mails.last.subject
    assert_equal Date.current, refund.reload.refunded_at.to_date

    assert pending.undo_payment
    assert_nil refund.reload.refunded_at
    again = booking.contact.reload.pending_reimbursement
    assert_no_difference -> { mails.size } do
      assert again.pay(seen: again.mark, paid_by: @anna, paid_on: Date.current, payment_method: "cash")
      assert again.undo_payment
      carry_out_all
    end
    assert_equal [refund], booking.contact.reload.pending_reimbursement.items
  end

  test "a card that was charged with Square goes back there: a task, and the person is told once it is done" do
    booking = by_square
    assert booking.cancel
    carry_out_all
    refund, task = Refund.sole, Task.where(kind: "square_refund").sole
    assert_equal ["Retorna 3.000 ¥ a Square", refund, 3.days.from_now.to_date], [task.name, task.subject, task.due_on]
    assert_equal [false, nil, nil], refund.values_at(:by_hand, :refunded_at, :reimbursement)
    assert_empty STRIPE.sent.select { it[:call] == :refund }
    assert_equal ["Inscripció cancel·lada: Castanyada"], mails.last(1).map(&:subject)

    assert task.finish(by: @anna)
    carry_out_all
    assert refund.reload.refunded_at
    assert_equal "Devolució feta: Castanyada", mails.last.subject
    assert_includes mails.last.text_part.body.decoded, "per la mateixa targeta"
    assert_not refund.pay_another_way(by: @anna)

    assert task.take_back
    assert_nil refund.reload.refunded_at
  end

  test "what Square refuses waits once among the reimbursements, and its task is over" do
    booking = by_square
    assert booking.cancel
    refund, task = Refund.sole, Task.where(kind: "square_refund").sole
    assert refund.pay_another_way(by: @anna)
    assert_not refund.reload.pay_another_way(by: @anna)
    assert_equal [@anna, nil], [task.reload.done_by, refund.refunded_at]
    assert_equal [refund], booking.contact.pending_reimbursement.items
    assert_not task.take_back
    carry_out_all
    assert_includes mails.map(&:subject), "Com vols rebre els diners?: Castanyada"
    assert_not_includes mails.map(&:subject), "Devolució feta: Castanyada"
  end

  test "what was never paid gives nothing back" do
    booking = confirmed
    assert booking.cancel
    assert_empty Refund.all
  end

  test "a refund that PayPay takes no more waits once among the reimbursements" do
    booking = paid
    STRIPE.refuses_refunds = "charge_expired_for_refund"
    assert booking.cancel
    carry_out_all
    refund = Refund.sole
    assert_equal ["done", true, nil], refund.values_at(:state, :by_hand, :refunded_at)
    assert_equal [refund], booking.contact.pending_reimbursement.items
    assert_empty Incident.all

    STRIPE.refuses_refunds = nil
    assert_not refund.try_again
    travel 1.day
    look_for_unfinished_work
    assert_equal 1, asked(:refund).size
  end

  test "a refund that is refused, when Stripe does not have the money any more, waits for a member to look and decide" do
    booking = paid
    STRIPE.refuses_refunds = "charge_already_refunded"
    STRIPE.claimed = true
    assert booking.cancel
    carry_out_all
    refund = Refund.sole
    assert_equal ["failed", false], refund.values_at(:state, :by_hand)
    assert_nil refund.reimbursement
    assert_nil Incident.sole.closed_at

    assert refund.pay_another_way(by: @anna)
    assert_not refund.reload.pay_another_way(by: @anna)
    assert_equal [refund], booking.contact.pending_reimbursement.items
    assert Incident.sole.closed_at
    carry_out_all
    assert_includes mails.last(2).map(&:subject), "Com vols rebre els diners?: Castanyada"
  end

  test "once an activity is cancelled nobody gives up a place alone, and what went back for it never goes back again" do
    booking = paid(adults: 2)
    booking.take_out booking.attendees.first, reason: nil
    given = paid(adults: 2)
    travel_to(@activity.starts_at - 4.days) { assert given.take_out(given.attendees.first) }
    @activity.reload.cancel by: @anna
    list = Activity::RefundList.new(@activity)
    [-> { given.reload.cancel }, -> { given.reload.take_out(*given.pieces) }].each { assert_not it.call }
    assert list.confirm(by: @anna, seen: list.mark)
    assert_equal 0, given.reload.paid_for(given.pieces)
    assert_equal 3000, given.payments.sole.refunded
  end

  test "a refund that finds no money waits with an incident, and is not given another way" do
    booking = paid
    STRIPE.refuses_refunds = "balance_insufficient"
    assert booking.cancel
    carry_out_all
    5.times do
      travel 1.hour
      look_for_unfinished_work
    end
    refund = Refund.sole
    assert_equal ["pending", false, nil], refund.values_at(:state, :by_hand, :refunded_at)
    assert_match(/prou diners/, Incident.sole.reason)
    assert_not_includes mails.map(&:subject), "Devolució feta: Castanyada"

    STRIPE.refuses_refunds = nil
    travel 1.day
    look_for_unfinished_work
    carry_out_all
    assert refund.reload.refunded_at
    assert Incident.sole.closed_at
    assert_equal "Devolució feta: Castanyada", mails.last.subject
  end

  test "a refund that waited for money until Stripe gave up waits among the reimbursements, and its incident ends" do
    booking = paid
    STRIPE.status_of_refunds = "pending"
    STRIPE.reason_of_refunds = "insufficient_funds"
    booking.cancel
    carry_out_all
    5.times do
      travel 1.hour
      look_for_unfinished_work
    end
    assert_nil Incident.sole.closed_at
    stripe_says_of Refund.sole, "refund.failed", status: "failed", failure_reason: "insufficient_funds"
    assert_equal [Refund.sole], booking.contact.pending_reimbursement.items
    assert Incident.sole.closed_at
  end

  test "an answer that was lost is asked for again, and the money goes back once" do
    booking = paid
    STRIPE.lose_answers
    assert booking.cancel
    carry_out_all
    assert_nil Refund.sole.refunded_at
    assert_equal 1, STRIPE.refunds.size

    STRIPE.lose_answers nil
    travel 5.minutes
    look_for_unfinished_work
    assert Refund.sole.refunded_at
    assert_equal 1, STRIPE.refunds.size
  end

  test "what Stripe says later about a refund counts" do
    booking = paid
    booking.cancel
    carry_out_all
    refund = Refund.sole
    assert refund.refunded_at

    2.times { stripe_says_of refund, "refund.failed", status: "failed", failure_reason: "expired_or_canceled_card" }
    assert_equal [true, nil, "done"], refund.reload.values_at(:by_hand, :refunded_at, :state)
    assert_equal [refund], booking.contact.pending_reimbursement.items
    assert_equal 1, mails.count { it.subject.start_with? "Com vols" }

    other = paid
    STRIPE.status_of_refunds = "requires_action"
    other.cancel
    carry_out_all
    stripe_says_of other.payments.sole.refunds.sole, "refund.updated", status: "succeeded"
    assert other.payments.sole.refunds.sole.refunded_at
  end

  test "a refund that was stopped in the pages of Stripe, or that the bank has claimed, is for the board and not sent another way" do
    booking = paid
    booking.cancel
    carry_out_all
    refund = Refund.sole
    stripe_says_of refund, "refund.failed", status: "canceled", failure_reason: "merchant_request"
    assert_equal [false, nil, "failed"], refund.reload.values_at(:by_hand, :refunded_at, :state)
    assert_equal refund, Incident.sole.record
    assert_nil refund.reimbursement
  end

  test "a refund that we gave up asking for is done when Stripe says so later" do
    booking = paid
    STRIPE.status_of_refunds = "pending"
    booking.cancel
    STRIPE.fail_with ApplicationGateway::Refused.new("Stripe: AuthenticationError 401")
    carry_out_all
    refund = Refund.sole
    assert_equal ["failed", nil], refund.values_at(:state, :refunded_at)

    STRIPE.fail_with nil
    stripe_says_of refund, "refund.updated", status: "succeeded"
    assert_equal "done", refund.reload.state
    assert refund.refunded_at
    assert Incident.sole.closed_at
    assert_not refund.pay_another_way(by: @anna)
  end

  test "a refund made by hand in the pages of Stripe is not ours" do
    WebhookEvent.receive source: "stripe", outside_id: "evt_x", payload: {id: "evt_x", type: "refund.updated", data: {object: {id: "re_x", status: "succeeded", metadata: {}}}}.to_json
    carry_out_all
    assert_equal "done", WebhookEvent.sole.state
  end

  test "a member gives back a part with a reason, and the place stays" do
    booking = paid(adults: 1, aprons: 2)
    payment = booking.payments.sole
    [{reason: "nope"}, {note: ""}, {amount: 0}, {amount: payment.amount + 1}, {seen: 1}].each { assert_not_predicate given_back(payment, amount: 3500, **it), :persisted?, it.to_s }
    refund = given_back(payment, amount: 3500)
    assert_predicate refund, :persisted?
    assert_not_predicate given_back(payment, amount: 100, seen: payment.amount), :persisted?
    carry_out_all

    assert_equal [@anna, "faulty"], [refund.decided_by, refund.reason]
    assert_equal ["confirmed", 3], [booking.reload.state, booking.pieces.size]
    assert_includes mails.last.text_part.body.decoded, "El davantal era trencat."
    assert_not booking.unpaid?
  end

  test "whoever is deleted leaves neither what they wrote nor what they were told" do
    booking = paid
    request = asked_for(booking)
    request.grant_part(100, by: @anna, answer: "Perquè sí, Nora")
    carry_out_all
    travel_to @activity.ends_at + 1.day
    booking.contact.destroy!

    assert_equal [nil, nil, nil], [*request.reload.values_at(:reason, :answer), Refund.sole.note]
    assert_equal 100, Refund.sole.amount
  end

  test "in Japanese the mails about the money are in Japanese" do
    booking = paid(language: "ja")
    booking.cancel
    carry_out_all
    assert_equal "返金手続き完了のお知らせ：焼き栗の会", mails.last.subject
    assert_includes mails.last.text_part.body.decoded, "ご利用の同じカードで、返金の手続きを行いました。"
  end

  private

  def paid(...)
    payment = paying(...)
    stripe_says "payment_intent.succeeded", payment
    payment.payable.reload
  end

  def by_square
    confirmed.tap { assert it.money_came(way: "square", received_at: Date.current, seen: it.total, by: @anna) }.reload
  end

  def came_after_all(booking, amount:) = booking.reload.money_came(way: "transfer", received_at: Date.current, seen: booking.total, by: @anna, amount:)

  def asked_for(booking)
    travel_to @activity.starts_at - 4.days
    assert booking.cancel(reason: "Estic malalta"), booking.errors.full_messages.to_s
    carry_out_all
    booking.refund_requests.sole
  end

  def given_back(payment, seen: payment.reload.left, reason: "faulty", note: "El davantal era trencat.", amount: seen)
    payment.refund_by_member(by: @anna, seen:, reason:, note:, amount:)
  end

  def stripe_says_of(refund, type, **object)
    id = "evt_#{SecureRandom.hex 4}"
    STRIPE.refunds[refund.id] = StripeGateway::Answer.new(id: refund.stripe_id, status: object[:status], reason: object[:failure_reason])
    WebhookEvent.receive source: "stripe", outside_id: id, payload: {id:, type:, data: {object: {id: refund.stripe_id, metadata: {refund: refund.id}, **object}}}.to_json
    carry_out_all
  end
end
