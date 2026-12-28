require "test_helper"
require "support/sample_bookings"

# What an activity tells the board by itself.
class Activity::NoticesTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include SampleBookings

  setup do
    LegalText.write_missing
    @activity = activities(:chestnuts)
    @anna = members(:anna)
    @activity.update! places: 3
    BoardNotice.delete_all
  end

  test "it is full once every place is somebody's, and not while one is only held" do
    confirmed adults: 2
    last = held
    assert_equal "none", @activity.reload.availability
    assert_empty told

    assert last.confirm(way_to_pay: "cash"), last.errors.full_messages.to_s
    assert_equal ["sold_out"], told
    @activity.reload.update! places: 2
    @activity.follow_bookings
    assert_equal ["sold_out"], told
  end

  test "a place that is free again, and then taken, is told again" do
    confirmed adults: 2
    first = confirmed
    assert first.cancel(by: @anna)
    assert_nil @activity.reload.told_full_at
    assert_equal ["sold_out"], told

    confirmed
    assert_equal ["sold_out"] * 2, told
  end

  test "one that nobody can sign up for is not full" do
    activity = Activity.create!(kind_name: "free", needs_sign_up: true, most_adults: 0, most_minors: 0, most_infants: 0, starts_at: 10.days.from_now, ends_at: 11.days.from_now)
    assert_equal "none", activity.reload.availability
    assert_empty activity.board_notices
  end

  test "one that is cancelled is not told as full" do
    confirmed adults: 3
    @activity.reload.update_columns told_full_at: nil, cancelled_at: Time.current
    BoardNotice.delete_all
    @activity.follow_bookings
    assert_empty told
  end

  test "each phase is told once" do
    activity = Activity.create!(kind_name: "free", starts_at: 10.days.from_now, ends_at: 10.days.from_now + 2.hours)
    activity.save_draft("ca", seen: nil, by: @anna, title: "Sopar", blocks: [{kind: "text", body: "<p>Hola</p>"}])
    activity = Activity.find(activity.id)
    2.times { assert activity.enter("save_the_date", by: @anna), activity.errors.full_messages.to_s }
    assert activity.enter("details", by: @anna)
    assert_not activity.enter("recap", by: @anna)
    travel_to activity.ends_at + 1.hour
    assert activity.enter("recap", by: @anna)

    assert_equal %w[save_the_date details recap], activity.board_notices.order(:id).pluck(:kind)
    activity.destroy!
    assert_empty BoardNotice.where(subject: activity)
  end

  test "one that is cancelled is told, with the list of who gets money back when there is one" do
    assert @activity.cancel(by: @anna)
    assert_not @activity.cancel(by: @anna)
    assert_equal ["activity_cancelled"], told

    assert @activity.take_up_again
    booking = confirmed
    assert booking.money_came(way: "cash", received_at: Date.current, seen: booking.total, by: @anna)
    assert @activity.reload.cancel(by: @anna)
    assert_equal %w[activity_cancelled activity_cancelled refund_list], told
  end

  private

  def told = BoardNotice.where(subject: @activity).order(:id).pluck(:kind)
end
