require "test_helper"
require "support/sample_bookings"
require "support/paying"

class Activity::CourseTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include SampleBookings
  include Paying

  setup do
    travel_to Time.current.beginning_of_minute
    @course = activities(:chestnuts)
    @course.update! kind_name: "course", starts_at: 10.days.from_now, ends_at: 40.days.from_now, sign_up_closes_at: 9.days.from_now, pay_later: %w[cash]
  end

  test "with one pupil it is called off three days before, and the pupil is told" do
    pupil = confirmed
    decide_after 7.days - 1.minute
    assert_equal [:to_be_decided, false], [@course.goes_ahead_state, @course.cancelled?]

    decide_after 1.minute
    assert_equal [true, nil, nil], [@course.cancelled?, @course.goes_ahead_at, @course.goes_ahead_state]
    assert_equal %w[course_called_off], @course.board_notices.pluck(:kind)
    assert_match "no es farà", mail_to(pupil, "called_off")
  end

  test "the notice of the cancellation is only for whoever did not get the mail of the course" do
    pupil = confirmed
    decide_after 7.days
    assert_empty @course.guest_notices
    assert_match "no es farà", mail_to(pupil, "called_off")

    assert @course.reload.take_up_again
    travel 1.minute
    @course.cancel by: members(:anna)
    assert_equal [pupil], @course.guest_notices.cancellation.sole.recipients
  end

  test "whoever waits for a place, or has no address, is in the notice of the cancellation" do
    @course.update! places: 2, bands_without_place: %w[adult], fewest: 1
    told, unreachable = confirmed, confirmed
    unreachable.update_columns email_address: nil
    waits = confirmed.tap { it.update_columns state: "waiting", waiting_since: Time.current }

    decide_after 7.days
    assert_predicate @course, :cancelled?
    assert_equal [told], Booking::Message.called_off.map(&:booking)
    assert_equal [unreachable, waits].sort_by(&:id), @course.guest_notices.cancellation.sole.recipients.sort_by(&:id)
  end

  test "all that was paid goes back when it is called off, online by itself and cash among the reimbursements" do
    @course.update! fewest: 3
    online = paying
    stripe_says "payment_intent.succeeded", online
    in_cash = confirmed
    assert in_cash.money_came(way: "cash", received_at: Date.current, seen: in_cash.total, by: members(:anna)), in_cash.errors.full_messages.to_s

    decide_after 7.days
    assert_equal %w[course_called_off], @course.board_notices.pluck(:kind)
    carry_out_all
    assert_equal [[3000, "activity_cancelled", nil]] * 2, Refund.all.map { [it.amount, it.reason, it.decided_by] }
    assert_equal [true, 3000], [online.refunds.sole.done?, in_cash.contact.pending_reimbursement.owed]
    assert_match "Et tornem tot el que has pagat", mail_to(online.payable, "called_off")
    assert_equal ["Devolució feta: Castanyada", "El curs no es fa: Castanyada"], mails.select { it.to == [online.payable.email_address] }.map(&:subject).last(2).sort
    assert_not @course.reload.take_up_again
    assert_empty Activity::RefundList.new(@course).bookings
  end

  test "nothing goes back when it goes ahead" do
    online = paying
    stripe_says "payment_intent.succeeded", online
    confirmed
    decide_after 7.days
    assert_equal [:goes_ahead, 0], [@course.goes_ahead_state, Refund.count]
  end

  test "with two pupils it goes ahead, once, and both are told" do
    pupils = [confirmed, confirmed]
    decide_after 7.days
    assert_equal [false, :goes_ahead, Time.current], [@course.cancelled?, @course.goes_ahead_state, @course.goes_ahead_at]
    pupils.each { assert_match "el curs es fa", mail_to(it, "goes_ahead") }

    @course.decide_whether_it_goes_ahead
    assert_equal %w[course_goes_ahead], @course.board_notices.pluck(:kind)
  end

  test "only pupils who are confirmed, still come and need a place count" do
    @course.update! bands_without_place: %w[infant]
    confirmed.cancel
    pair = confirmed(adults: 2, infants: 1)
    assert_equal 2, @course.pupils
    assert pair.take_out(pair.attendees.find { it.category == "adult" }, by: members(:anna)), pair.errors.full_messages.to_s
    assert_equal 1, @course.pupils
    decide_after 7.days
    assert_predicate @course, :cancelled?
  end

  test "it waits for somebody who is paying, and no longer than the payment lasts" do
    @course.update! sign_up_closes_at: 10.days.from_now
    confirmed
    travel_to @course.decided_at - 1.minute
    held
    decide_after 1.minute
    assert_equal [:to_be_decided, false], [@course.goes_ahead_state, @course.cancelled?]

    # The place that was held is free by the first of them, and the decision looks again after it.
    decide_after 2.hours
    decide_after CourseDecision::WAIT_FOR_A_PUPIL
    assert_predicate @course, :cancelled?
  end

  test "it waits for somebody who was offered a place, until the offer ends" do
    @course.update! places: 2, sign_up_closes_at: 10.days.from_now
    couple = confirmed(adults: 2)
    next_one = waiting
    travel_to @course.decided_at - 1.hour
    assert couple.reload.take_out(couple.attendees.first, by: members(:anna)), couple.errors.full_messages.to_s
    assert_predicate next_one.reload, :offered?
    decide_after 1.hour
    assert_equal [:to_be_decided, false], [@course.goes_ahead_state, @course.cancelled?]

    decide_after Booking::WaitingList::OFFERED_FOR
    decide_after CourseDecision::WAIT_FOR_A_PUPIL
    assert_predicate @course, :cancelled?
  end

  test "it waits for nobody on the last day, and calls off nothing that has begun" do
    @course.update! sign_up_closes_at: 10.days.from_now
    confirmed
    travel_to @course.starts_at - 1.day - 1.minute
    held
    assert_predicate @course.reload, :waits_for_a_pupil?
    travel 1.minute
    assert_not_predicate @course, :waits_for_a_pupil?

    travel_to @course.starts_at
    @course.decide_whether_it_goes_ahead
    assert_not_predicate @course, :cancelled?
    travel_to @course.starts_at - 1.minute
    @course.decide_whether_it_goes_ahead
    assert_predicate @course, :cancelled?
  end

  test "nobody is reminded of a course before it is decided" do
    @course.update! starts_at: @course.starts_at.change(hour: 19), announced_at: Time.current
    2.times { confirmed }
    travel_to @course.decided_at.change(hour: 8)
    GuestNotice.prepare_reminders
    assert_empty @course.guest_notices

    travel_to @course.decided_at
    look_for_unfinished_work
    travel_to @course.decided_at.next_day.change(hour: 8)
    GuestNotice.prepare_reminders
    assert_equal %w[reminder], @course.guest_notices.reload.map(&:kind)
  end

  test "cash that is noted after it was called off goes back at once, and not when a member had cancelled it" do
    late = confirmed
    decide_after 7.days
    assert note_cash(late.reload), late.errors.full_messages.to_s
    assert_equal [[3000, "activity_cancelled"]], Refund.all.map { [it.amount, it.reason] }

    @course.update_columns cancelled_by_id: members(:anna).id
    assert_not_predicate @course.reload, :called_off?
  end

  test "cash of somebody who was deleted is noted after it was called off, and nobody is left to give it back to" do
    late = confirmed
    decide_after 7.days
    late.update_columns contact_id: nil
    assert note_cash(late.reload), late.errors.full_messages.to_s
    assert_equal [1, 0], [late.payments.count, Refund.count]
  end

  test "a course that was called off stays so when a member changes its day" do
    decide_after 7.days
    assert_predicate @course, :called_off?
    [1.month, -10.days].each do |time|
      @course.update! starts_at: @course.starts_at + time, ends_at: @course.ends_at + time
      assert_predicate @course.reload, :called_off?
    end
  end

  test "whoever already got all back is not promised it again" do
    @course.update! fewest: 3
    online = paying
    stripe_says "payment_intent.succeeded", online
    assert_predicate online.reload.refund_by_member(by: members(:anna), seen: online.left, reason: "other", amount: "3000", note: "Per error."), :persisted?
    carry_out_all
    decide_after 7.days
    assert_no_match(/Et tornem tot/, mail_to(online.payable, "called_off"))
    assert_equal 1, Refund.count
  end

  test "money that arrives after it was called off goes back by itself, also of somebody who had chosen to pay later" do
    online = paying
    assert online.payable.reload.confirm(way_to_pay: "cash"), online.payable.errors.full_messages.to_s
    @course.reload.decide_whether_it_goes_ahead
    assert_equal [true, 0], [@course.cancelled?, Refund.count]

    stripe_says "payment_intent.succeeded", online
    assert_equal [[online, "not_expected"]], Refund.all.map { [it.payment, it.reason] }
  end

  test "another minimum decides, which cannot be more than the places" do
    @course.update! fewest: 1
    confirmed
    decide_after 7.days
    assert_equal :goes_ahead, @course.goes_ahead_state

    @course.places = 3
    @course.fewest = 4
    assert_not_predicate @course, :valid?
    assert_equal ["no pot ser més gran que el nombre de places"], @course.errors[:fewest]
  end

  test "the day of the decision follows the course" do
    @course.update! starts_at: 20.days.from_now
    assert_equal 17.days.from_now, @course.course_decision.due_at

    @course.update! starts_at: 2.days.from_now, sign_up_closes_at: 1.day.from_now
    assert_nil @course.reload.course_decision
    decide_after 1.hour
    assert_equal [false, nil], [@course.cancelled?, @course.goes_ahead_state]
  end

  test "another kind has neither a minimum nor a decision, and a course again decides again" do
    @course.update! goes_ahead_at: Time.current
    @course.update! kind_name: "paid"
    assert_equal [nil, nil, nil], [@course.fewest, @course.goes_ahead_at, @course.reload.course_decision]

    @course.update! kind_name: "course"
    assert_equal :to_be_decided, @course.goes_ahead_state
  end

  test "one whose details nobody has published is not called off" do
    @course.update_columns phase: "save_the_date"
    assert_nil @course.goes_ahead_state
    decide_after 7.days
    assert_equal [false, nil], [@course.cancelled?, @course.goes_ahead_state]
  end

  test "a copy has the same minimum and a decision of its own" do
    @course.update! fewest: 5
    copy = @course.duplicate(by: members(:anna), starts_at: 60.days.from_now)
    assert_equal [5, 57.days.from_now], [copy.fewest, copy.course_decision.due_at]
  end

  test "more than 50,000 yen and more than two months, both at once, are refused" do
    adult = @course.rates.find { it.category == "adult" }
    @course.ends_at = @course.starts_at + 3.months
    adult.price = 50_000
    assert_predicate @course, :valid?
    adult.price = 50_001
    assert_not_predicate @course, :valid?
    assert_equal [LongContract.refusal], @course.errors[:rates]
    @course.ends_at = @course.starts_at + 2.months
    assert_predicate @course, :valid?
  end

  private

  def note_cash(booking) = booking.money_came(way: "cash", received_at: Date.current, seen: booking.total, by: members(:anna))

  def decide_after(time)
    travel time
    look_for_unfinished_work
    @course.reload
  end

  def mail_to(booking, kind)
    booking.messages.find_by!(kind:)
    carry_out_all
    mail = mails.find { it.to == [booking.email_address] && it.subject.start_with?((kind == "goes_ahead") ? "El curs es fa" : "El curs no es fa") }
    mail.text_part.decoded
  end
end
