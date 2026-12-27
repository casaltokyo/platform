require "test_helper"
require "support/edge_purges"

# Nothing is saved when a sign-up opens or closes, or when an activity finishes. The purges of those
# moments are written when the dates are.
class Activity::ClockTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include EdgePurges

  setup do
    travel_to Time.zone.local(2027, 6, 7, 12)
    @activity = activities(:dinner)
    @opens, @closes, @starts, @ends = Time.zone.local(2027, 6, 8, 10), Time.zone.local(2027, 6, 10, 23, 59), Time.zone.local(2027, 6, 13, 18), Time.zone.local(2027, 6, 13, 21)
    set_dates
    EdgePurge.where.not(reason: "clock").delete_all
    clear_enqueued_jobs
  end

  test "each moment that changes the page has its purge, of the page and of the lists" do
    assert_equal [@opens, @closes, @ends], EdgePurge.clock.distinct.pluck(:due_at).sort
    assert_equal @activity.purge_tags.sort, EdgePurge.clock.where(due_at: @closes).pluck(:tag).sort

    @activity.update! sign_up_closes_at: nil
    assert EdgePurge.clock.exists?(due_at: @starts)
  end

  test "an internal activity purges nothing, until it gets a page" do
    EdgePurge.delete_all
    meeting = Activity.create!(kind_name: "internal", starts_at: @starts, ends_at: @ends)
    assert_empty EdgePurge.clock

    meeting.update! kind_name: "free"
    assert_equal [@starts, @ends], EdgePurge.clock.distinct.pluck(:due_at).sort
  end

  test "the page is purged within a minute of the closing, without anybody touching it" do
    travel_to @closes - 5.seconds
    EdgePurge.clock.where(due_at: @opens).delete_all
    let_pass 4.seconds
    assert_empty purges
    let_pass 60.seconds

    assert_equal [@activity.purge_tags.sort], purges.map(&:sort).uniq
    assert_equal 2, purges.size, "one at the closing, and the one that follows every purge"
  end

  test "a clock that was stopped for an hour across the closing purges once when it returns" do
    EdgePurge.clock.where(due_at: @opens).delete_all
    travel_to @closes + 40.minutes
    assert_equal :closed, @activity.sign_up_state
    UnfinishedWorkJob.perform_later
    run_due_jobs

    assert_equal [@activity.purge_tags.sort], purges.map(&:sort)
    3.times do
      UnfinishedWorkJob.perform_later
      run_due_jobs
    end
    assert_equal 1, purges.size
    assert_equal [@ends], EdgePurge.clock.distinct.pluck(:due_at)
  end

  private

  def set_dates
    @activity.update! starts_at: @starts, ends_at: @ends, sign_up_opens_at: @opens, sign_up_closes_at: @closes
  end
end
