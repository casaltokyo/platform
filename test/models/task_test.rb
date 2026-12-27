require "test_helper"

class TaskTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2126, 10, 25, 12)
    @anna, @bernat = members(:anna, :bernat)
    @activity = activities(:chestnuts)
    @task = tasks(:buy_chestnuts)
  end

  test "any part asks for one with a line, and has one of each kind until it is done" do
    task = ask
    assert_equal [@activity, "photo", Date.current, nil], task.values_at(:subject, :kind, :due_on, :responsible)
    assert_equal task, ask("Un altre nom")
    assert_equal "Treu la foto d'Instagram", task.reload.name
    assert_equal [@bernat, Date.new(2126, 10, 27)], Task.ask("Una altra", kind: "other", about: @activity, responsible: @bernat, due_on: Date.new(2126, 10, 27)).values_at(:responsible, :due_on)

    task.finish by: @anna
    assert_not_equal task, ask
  end

  test "its record hears that it was done, once, and in the same transaction" do
    heard = []
    activity_answering(:task_done, ->(task) { heard << task }) do
      @task.finish by: @anna
      assert @task.finish(by: @bernat)
    end

    assert_equal [@task], heard
    assert_equal [Time.current, @anna], @task.reload.values_at(:done_at, :done_by)

    task = ask
    activity_answering(:task_done, ->(_) { raise "The record could not be saved" }) do
      assert_raises(RuntimeError) { task.finish by: @anna }
    end
    assert_not_predicate task.reload, :done?
  end

  test "one that was done by mistake goes back, unless its record says that it cannot" do
    @task.finish by: @anna
    assert @task.take_back
    assert_equal [nil, nil], @task.reload.values_at(:done_at, :done_by)

    @task.finish by: @anna
    activity_answering(:task_taken_back, ->(_) { false }) { assert_not @task.take_back }
    assert_predicate @task.reload, :done?
  end

  test "the board is told of those that are due, once for each day they are for" do
    assert_empty Task.due_and_untold
    travel_to @task.due_on.beginning_of_day
    assert_equal [@task], Task.due_and_untold
    @task.update! told_at: Time.current
    assert_empty Task.due_and_untold

    @task.update! due_on: Date.tomorrow
    assert_empty Task.due_and_untold
    travel 1.day
    assert_equal [@task], Task.due_and_untold
    @task.finish by: @anna
    assert_empty Task.due_and_untold
  end

  test "nobody hears of the tasks of an activity that was cancelled, and the others stay" do
    free = Task.create!(name: "Trucar al banc", due_on: Date.current)
    asked = Task.ask("Retorna-ho", kind: "refund", about: @activity)
    assert_equal [@task, asked, free].sort_by(&:id), Task.waiting.order(:id)
    @activity.cancel by: @anna
    assert_equal [free], Task.waiting

    @activity.take_up_again
    assert_equal 3, Task.waiting.count
  end

  test "a date that a member writes moves with the activity too" do
    @task.update! due_on: "2126-10-22"
    @activity.reload.update! starts_at: "2126-11-08T16:00", ends_at: "2126-11-08T22:00"
    assert_equal Date.new(2126, 10, 29), @task.reload.due_on
  end

  test "one that was done stays where it was when the activity moves, and goes to its new day when it is taken back" do
    @task.finish by: @anna
    @activity.reload.update! starts_at: "2126-11-08T16:00", ends_at: "2126-11-08T22:00"
    @task.reload.update! details: "Cinc quilos"
    assert_equal [Date.new(2126, 10, 30), 2], @task.values_at(:due_on, :days_before)
    assert @task.take_back
    assert_equal [Date.new(2126, 11, 6), 2], @task.reload.values_at(:due_on, :days_before)
  end

  test "a day that is years away from the activity is refused" do
    assert_not @task.update(due_on: "2116-10-30")
    assert @task.errors.of_kind?(:due_on, :invalid)
  end

  test "what the application asked for keeps its day, and belongs to that activity alone" do
    asked = ask
    @activity.reload.update! starts_at: "2126-11-08T16:00", ends_at: "2126-11-08T22:00"
    assert_equal Date.new(2126, 10, 25), asked.reload.due_on

    assert_equal ["Comprar les castanyes"], @activity.reload.duplicate(by: @anna, starts_at: "2127-11-07T16:00").tasks.map(&:name)
    manual = Manual.of(@activity.series)
    assert_equal ["Comprar les castanyes"], manual.manual_tasks.map(&:name)
    assert_empty manual.lacking(@activity.reload)
  end

  test "one that nobody has, or only somebody who left, can be taken by the first who wants it" do
    assert_not @task.give_to(@bernat)
    assert @anna.remove(by: @bernat)
    assert @task.reload.give_to(@bernat)
    assert_equal @bernat, @task.reload.responsible

    outside = Task.create!(name: "Rentar plats", due_on: Date.current, role: "Voluntaris")
    assert_not outside.give_to(@bernat)
  end

  test "the list puts what is late first, then the next seven days, then the rest" do
    days = [-1, 0, 7, 8].map { Task.new(name: "Dia #{it}", due_on: Date.current + it) }
    list = Task::List.new(days.shuffle)
    assert_equal({late: ["Dia -1"], soon: ["Dia 0", "Dia 7"], later: ["Dia 8"]}, list.groups.transform_values { |tasks| tasks.map(&:name) })
    assert_equal [:later], Task::List.new(days.last(1)).groups.keys
  end

  test "the tasks of a deleted activity go with it" do
    activity = Activity.create!(kind_name: "internal", starts_at: 1.day.from_now, ends_at: 2.days.from_now)
    activity.tasks.create! name: "Demanar la sala", due_on: Date.current
    assert_difference -> { Task.count }, -1 do
      activity.reload.destroy!
    end
  end

  private

  # In the place of what HasTasks says for every record.
  def activity_answering(name, answer)
    Activity.define_method(name, &answer)
    yield
  ensure
    Activity.remove_method(name)
  end

  def ask(name = "Treu la foto d'Instagram") = Task.ask(name, kind: "photo", about: @activity)
end
