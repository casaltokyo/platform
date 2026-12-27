require "test_helper"
require "support/sample_bookings"
require "support/sample_plans"

class RecapTest < ActiveSupport::TestCase
  include SampleBookings
  include SamplePlans

  setup do
    travel_to Time.zone.local(2026, 12, 14, 9)
    @anna = members(:anna)
  end

  test "a report has from 400 to 3,000 characters, however the browser ends a line" do
    recap = recap_of(finished)
    {399 => false, 400 => true, 3_000 => true, 3_001 => false}.each do |length, valid|
      recap.report = "a" * length
      assert_equal valid, recap.valid?, length
    end
    recap.report = "a\r\n" * 200
    assert_not recap.valid?
    assert_equal ["ha de tenir entre 400 i 3.000 caràcters, i en té 399"], recap.errors[:report]
  end

  test "it is only written of what has happened" do
    assert_not recap_of(activities(:dinner)).valid?
    cancelled = dinner_on("2026-12-20T18:00").tap { it.cancel by: @anna }
    travel_to Time.zone.local(2027, 1, 5)
    assert_not recap_of(cancelled).valid?
  end

  test "the platform asks once for how an activity went, and gives it to whoever was responsible" do
    activity = finished responsible: @anna
    2.times { Recap.ask_for_missing }

    task = activity.tasks.where(kind: "recap").sole
    assert_equal ["Explica com ha anat: Sopar d'hivern", Date.new(2026, 12, 21), @anna], [task.name, task.due_on, task.responsible]
    task.finish by: @anna
    Recap.ask_for_missing
    assert_equal 1, activity.tasks.where(kind: "recap").count
  end

  test "who has left the board is not asked" do
    activity = finished responsible: @anna, second_responsible: members(:bernat)
    @anna.update! removed_at: Time.current
    Recap.ask_for_missing
    assert_equal members(:bernat), activity.tasks.sole.responsible
  end

  test "nothing is asked of what has not finished, was not announced, was cancelled, is old, is a session or has a recap" do
    finished announced_at: nil
    finished cancelled_at: Time.current
    finished kind_name: "session"
    finished starts_at: "2026-11-01T18:00"
    recap_of(finished).save!
    dinner_on "2026-12-20T18:00", announced_at: Time.current

    assert_no_difference(-> { Task.count }) { Recap.ask_for_missing }
    course = finished kind_name: "course"
    RecapRequestsJob.perform_now
    assert_equal course, Task.where(kind: "recap").sole.subject
  end

  test "one that is put off after it was asked about is asked about again when it has been held" do
    activity = finished
    Recap.ask_for_missing
    activity.tasks.sole.finish by: @anna
    activity.update! starts_at: "2026-12-19T18:00", ends_at: "2026-12-19T21:00"
    assert_empty activity.tasks.reload
    travel_to Time.zone.local(2026, 12, 20, 9)
    Recap.ask_for_missing
    assert_not activity.tasks.reload.sole.done?
    activity.update! ends_at: "2026-12-19T20:00"
    assert_equal 1, activity.tasks.reload.count
  end

  test "writing it ends the task, which then cannot be taken back" do
    activity = finished
    Recap.ask_for_missing
    task = activity.tasks.where(kind: "recap").sole
    recap = Recap.begin_for(activity)
    assert_not recap.save_and_finish({adults: 1, minors: 0, infants: 0, report: "Curt"}, read: nil, by: @anna)
    assert_not task.reload.done?
    assert recap.save_and_finish({adults: 1, minors: 0, infants: 0, report: REPORT}, read: nil, by: @anna)
    assert_equal @anna, task.reload.done_by
    assert_not task.take_back
  end

  test "it begins with those who had a place" do
    confirmed adults: 2, infants: 1
    recap = Recap.begin_for(activities(:chestnuts))
    assert_equal [2, 0, 1], [recap.adults, recap.minors, recap.infants]
    assert_nil Recap.begin_for(finished).adults
  end

  test "the newest of what to change comes first" do
    older = recap_of(finished(starts_at: "2025-12-13T18:00"), next_time: "Primer").tap(&:save!)
    newer = recap_of(finished, next_time: "Segon").tap(&:save!)
    assert_equal [newer, older], series(:winter_dinner).recaps.with_lesson.to_a
  end

  test "a post begins with the report, once, and its text is only text" do
    recap = recap_of(finished, report: "#{REPORT}\n\nFi <b>de</b>\nfesta").tap(&:save!)
    post = recap.begin_post(by: @anna)
    assert_equal post, Recap.find(recap.id).begin_post(by: @anna)

    draft = post.reload.current_editions.sole
    assert_equal ["Sopar d'hivern", "ca", true], [draft.title, draft.language, draft.draft?]
    assert_includes draft.blocks.sole.body.to_s, "<p>Fi &lt;b&gt;de&lt;/b&gt;<br>festa</p>"
    post.destroy!
    assert_nil recap.reload.post
  end

  private

  REPORT = "Vam sopar plegats i vam cantar. " * 13

  def finished(starts_at: "2026-12-12T18:00", **) = dinner_on(starts_at, announced_at: Time.zone.local(2026, 10, 1), **)

  def recap_of(activity, report: REPORT, **) = Recap.new(activity:, adults: 10, minors: 2, infants: 0, report:, **)
end
