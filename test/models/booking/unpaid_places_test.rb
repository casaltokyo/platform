require "test_helper"
require "support/sample_bookings"

class Booking::UnpaidPlacesTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include SampleBookings

  setup do
    LegalText.write_missing
    only_paid_later
    @activity = activities(:chestnuts)
    @activity.update! pay_until: @activity.starts_at - 10.days, places: 2
  end

  test "whoever has not paid is reminded once before the date, and the day after it the board has the list" do
    booking, paid = confirmed, confirmed
    paid.money_came way: "cash", received_at: Date.current, seen: paid.total, by: members(:anna)
    travel_to @activity.pay_until - 5.days
    look
    assert_empty Booking::Message.payment_reminder

    travel_to @activity.pay_until - 2.days
    2.times { look }
    assert_equal [booking], Booking::Message.payment_reminder.map(&:booking)
    travel_to @activity.pay_until + 1.minute
    look
    assert_not booking.reload.overdue?
    assert_empty tasks

    travel_to @activity.pay_until + 1.day
    2.times { look }
    assert_equal [booking], @activity.reload.overdue_bookings
    assert_equal "Cobra o allibera les places sense pagar: Castanyada", tasks.sole.name
  end

  test "a place that is released is offered to whoever waits, and the task ends with the last one" do
    booking = confirmed adults: 2
    in_line = waiting
    travel_to @activity.pay_until + 1.day
    look
    assert booking.reload.cancel(by: members(:anna), seen: "confirmed")

    assert_equal ["cancelled", "offered"], [booking.state, in_line.reload.state]
    assert tasks.sole.done?
  end

  test "an old page does not release the place of somebody who has more time to pay by now" do
    booking = confirmed
    travel_to @activity.pay_until + 1.day
    seen = booking.reload.standing
    @activity.reload.update! pay_until: 5.days.from_now
    assert_not booking.reload.cancel(by: members(:anna), seen:)
    assert_predicate booking.reload, :confirmed?
  end

  test "whoever signs up after the date gets no reminder, and is on the list at once" do
    travel_to @activity.starts_at - 3.days
    @activity.update! sign_up_closes_at: @activity.starts_at
    booking = confirmed
    assert booking.reload.overdue?
    look
    assert_empty Booking::Message.payment_reminder
    assert_equal 1, tasks.count

    tasks.sole.finish by: members(:anna)
    look
    assert_equal 1, tasks.count
    travel 1.hour
    confirmed
    look
    assert_equal 2, tasks.count
  end

  test "a date to pay that is put off ends the task, and the board is asked again when the new one has passed" do
    confirmed
    travel_to @activity.pay_until + 1.day
    look
    @activity.update! pay_until: 3.days.from_now
    assert tasks.sole.done?
    travel_to @activity.pay_until + 1.day
    look
    assert_equal [1, 1], [tasks.done.count, tasks.undone.count]
  end

  test "a reminder that is late, or for somebody without an address, does not leave" do
    booking, silent = confirmed, confirmed
    silent.update_columns email_address: nil
    travel_to @activity.pay_until - 2.days
    look
    assert_equal [booking], Booking::Message.payment_reminder.map(&:booking)
    travel_to @activity.pay_until + 1.day
    assert_not booking.reload.messages.payment_reminder.sole.current?
  end

  test "whoever signs up later on the last day to pay is late at once, and whoever did before has that day" do
    travel_to @activity.pay_until - 1.minute
    before = confirmed
    travel_to @activity.pay_until + 1.minute
    after = confirmed
    assert_equal [false, true], [before, after].map { it.reload.overdue? }
  end

  test "two that look at once remind once" do
    booking = confirmed
    travel_to @activity.pay_until - 2.days
    2.times { Booking.find(booking.id).remind_to_pay }
    assert_equal 1, booking.messages.payment_reminder.count
  end

  test "the reminder says how much and until when, in the language of the booking" do
    confirmed language: "ja"
    travel_to @activity.pay_until - 2.days
    look
    perform_enqueued_jobs only: CarryOutJob
    mail = mails.last
    assert_equal "お支払いのお願い：焼き栗の会", mail.subject
    ["3,000円", "お支払い期限："].each { assert_includes mail.text_part.decoded, it }
  end

  test "whoever pays before the reminder leaves is not asked" do
    booking = confirmed
    travel_to @activity.pay_until - 2.days
    look
    booking.reload.money_came way: "cash", received_at: Date.current, seen: booking.total, by: members(:anna)
    assert_not booking.messages.payment_reminder.sole.current?
  end

  private

  def look = UnpaidPlacesJob.perform_now
  def tasks = @activity.tasks.where(kind: Activity::UNPAID)
  def mails = Fake::PostmarkGateway.sent.filter_map { it[:mail] }
end
