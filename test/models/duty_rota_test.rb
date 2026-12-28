require "test_helper"
require "support/sample_conversations"

class DutyRotaTest < ActiveSupport::TestCase
  include SampleConversations

  setup do
    Conversation.destroy_all
    BoardNotice.delete_all
    travel_to Time.zone.parse("2027-01-15 10:00")
    @anna, @bernat = members(:anna, :bernat)
    @clara = Member.create!(name: "Clara Prova", email_address: "clara@example.com")
  end

  test "a turn is two months, from an even one" do
    assert_equal [Date.new(2026, 12, 1), Date.new(2026, 12, 1), Date.new(2027, 2, 1)], [Date.new(2026, 12, 31), Date.new(2027, 1, 31), Date.new(2027, 2, 1)].map { DutyTurn.beginning_on it }
    assert_equal Date.new(2027, 1, 31), DutyTurn.new(starts_on: Date.new(2026, 12, 1)).ends_on
  end

  test "the first turns that are chosen give the order of the others" do
    choose @bernat, @anna, @clara
    assert_equal [@bernat, @anna, @clara, @bernat, @anna, @clara], members_in_turn
  end

  test "it goes on by itself, and a swap stays" do
    choose @bernat, @anna, @clara, @anna, @bernat
    travel_to Time.zone.parse("2027-06-02 10:00")
    DutyRotaJob.perform_now
    assert_equal [@anna, @bernat], members_in_turn.first(2)
    assert_equal 6, members_in_turn.compact.size
    assert members_in_turn.each_cons(2).none? { |one, next_one| one == next_one }
  end

  test "whoever is left out of a new rota does not come back, and whoever is in it stays" do
    choose @clara, @bernat, @anna
    travel_to Time.zone.parse("2027-06-02 10:00")
    DutyRotaJob.perform_now
    choose @bernat, @anna
    assert_equal [@bernat, @anna] * 3, members_in_turn
    3.times do
      travel_to 2.months.from_now
      DutyRotaJob.perform_now
    end
    assert_equal [@anna, @bernat] * 3, members_in_turn
  end

  test "with more members than turns in a year, each keeps theirs, also after a swap or when somebody leaves" do
    all = [@anna, @bernat, @clara] + Array.new(4) { Member.create!(name: "Prova #{it}", email_address: "prova#{it}@example.com") }
    choose(*all)
    choose @bernat, @anna, *all.drop(2)
    travel_to 2.months.from_now
    DutyRotaJob.perform_now
    assert_equal [@anna, *all.drop(2), @bernat], members_in_turn

    all.last.remove by: @anna
    choose @anna, @clara
    travel_to 2.months.from_now
    DutyRotaJob.perform_now
    assert_equal [@clara, @anna] * 3, members_in_turn
  end

  test "an empty rota stays empty, and one of a single member is all theirs" do
    DutyRotaJob.perform_now
    assert_empty DutyTurn.all
    choose @anna
    assert_equal [@anna] * 6, members_in_turn
  end

  test "whoever leaves the board has no turns any more" do
    choose @bernat, @anna, @clara
    @bernat.remove by: @anna
    assert_nil DutyTurn.member
    assert_nil conversation.responsible

    DutyRotaJob.perform_now
    assert_not_includes members_in_turn, @bernat
    assert_equal [@clara, @anna, @clara], members_in_turn.first(3)
    assert_equal 6, members_in_turn.compact.size
  end

  test "a new conversation is of whoever is on duty that day" do
    choose @bernat, @anna
    assert_equal @bernat, conversation.responsible
    travel_to Time.zone.parse("2027-02-01 00:00")
    assert_equal @anna, conversation.responsible
  end

  test "two members who change it at once do not undo each other" do
    seen = DutyRota.new.mark
    choose @bernat
    assert_raises(DutyRota::Conflict) { DutyRota.new.save({}, seen:) }
  end

  test "three working days without an answer make one reminder" do
    travel_to Time.zone.parse("2027-01-07 10:00")
    late = conversation
    BoardNotice.delete_all

    # Saturday, Sunday and Monday the 11th, which is a holiday, do not count.
    {"2027-01-08 11:00" => 0, "2027-01-11 11:00" => 0, "2027-01-13 09:00" => 0, "2027-01-13 10:00" => 1, "2027-01-14 10:00" => 1}.each do |time, reminders|
      travel_to Time.zone.parse(time)
      LateConversationsJob.perform_now
      assert_equal [["late_message", late]] * reminders, BoardNotice.all.map { [it.kind, it.subject] }, time
    end
  end

  test "nobody is reminded of what is answered, nor on a day when nobody works" do
    travel_to Time.zone.parse("2027-01-04 10:00")
    late, answered = conversation, conversation
    answered.settle "answered", by: @anna, seen: answered.mark
    BoardNotice.delete_all
    travel_to Time.zone.parse("2027-01-11 11:00")
    LateConversationsJob.perform_now
    assert_empty BoardNotice.all

    travel_to Time.zone.parse("2027-01-12 11:00")
    parts(:inbox).switch_off
    LateConversationsJob.perform_now
    assert_empty BoardNotice.all

    parts(:inbox).switch_on
    LateConversationsJob.perform_now
    assert_equal [late], BoardNotice.all.map(&:subject)
  end

  test "it reminds again when the person writes after an answer and waits once more" do
    late = conversation
    travel 1.week
    LateConversationsJob.perform_now
    late.reload.settle "answered", by: @anna, seen: late.mark
    late.receive "I on?"
    travel 1.week
    2.times { LateConversationsJob.perform_now }
    assert_equal 2, BoardNotice.where(kind: "late_message").count
  end

  private

  def choose(*members)
    rota = DutyRota.new
    rota.save rota.beginnings.map(&:iso8601).zip(members.map(&:id)).to_h, seen: rota.mark
  end

  def members_in_turn = DutyRota.new.turns.map(&:member)
end
