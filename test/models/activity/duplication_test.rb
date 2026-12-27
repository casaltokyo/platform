require "test_helper"

class Activity::DuplicationTest < ActiveSupport::TestCase
  setup do
    @original = activities(:chestnuts)
    @copy = @original.duplicate(by: members(:anna), starts_at: "2127-10-31T15:00")
  end

  test "a copy is on the new day, with its sign-up as many days before, and nobody sees it" do
    assert_equal ["tentative", nil, nil, nil], @copy.values_at(:phase, :announced_at, :cancelled_at, :hidden_at)
    assert_equal [Time.zone.local(2127, 10, 31, 15), Time.zone.local(2127, 10, 31, 21)], @copy.values_at(:starts_at, :ends_at)
    assert_equal [Time.zone.local(2027, 1, 9, 10), Time.zone.local(2127, 10, 28, 23, 59)], @copy.values_at(:sign_up_opens_at, :sign_up_closes_at)
    assert_equal @original.values_at(:kind_name, :series_id, :venue_id, :places, :responsible_id, :second_responsible_id), @copy.values_at(:kind_name, :series_id, :venue_id, :places, :responsible_id, :second_responsible_id)
    assert_nil @copy.poster
    assert_not_predicate @copy, :visible?
    assert_equal "/activitats/castanyada-2127", @copy.path
  end

  test "its texts are drafts, and announcing it leaves the Japanese one so" do
    assert_equal %w[draft draft], %w[ca ja].map { @copy.newest_edition(it).state }
    assert_equal ["Castanyada", "焼き栗の会"], %w[ca ja].map { @copy.newest_edition(it).title }
    assert_equal "Farem castanyes i panellets.", @copy.newest_edition("ca").blocks.sole.body.to_plain_text

    assert @copy.enter("details", by: members(:anna))
    @copy.reload
    assert_equal [true, nil], [@copy.visible?, @copy.live_edition("ja")]
    assert_equal "ca", @copy.edition_for("ja").language
    assert_not_includes Activity.shown_in("ja"), @copy
  end

  test "it has prices of its own" do
    assert_equal @original.rates.map { it.slice(:category, :name_ca, :name_ja, :price, :stock) }, @copy.rates.map { it.slice(:category, :name_ca, :name_ja, :price, :stock) }
    @copy.rates.first.update! price: 1
    assert_equal 3000, @original.rates.reload.first.price
  end

  test "the year in a title is the new one" do
    walk = activities(:walk)
    walk.save_draft("ca", seen: walk.newest_edition("ca").mark, by: nil, title: "Passejada 2026, km 12026", blocks: [])
    walk.save_draft("ja", seen: walk.newest_edition("ja")&.mark, by: nil, title: "2026年の散歩", blocks: [])
    copy = walk.duplicate(by: nil, starts_at: "2027-02-09T10:00")

    assert_equal "Passejada 2027, km 12026", copy.newest_edition("ca").title
    assert_equal "2027年の散歩", copy.newest_edition("ja").title
    assert_equal "/activitats/passejada-2027-km-12026", copy.path
  end

  test "the sign-up of a copy closes at the latest when the copy ends" do
    @original.update! sign_up_closes_at: @original.ends_at
    copy = @original.duplicate(by: nil, starts_at: "2128-10-31T10:00")

    assert_equal [Time.zone.local(2128, 10, 31, 16)] * 2, [copy.ends_at, copy.sign_up_closes_at]
  end

  test "a sign-up of the same day keeps its distance when the copy is earlier in the day" do
    @original.update! sign_up_opens_at: "2126-11-01T14:00", sign_up_closes_at: "2126-11-01T15:30"
    copy = @original.duplicate(by: nil, starts_at: "2128-10-31T10:00")
    assert_equal [Time.zone.local(2128, 10, 31, 8), Time.zone.local(2128, 10, 31, 9, 30)], copy.values_at(:sign_up_opens_at, :sign_up_closes_at)

    @original.update! sign_up_closes_at: nil
    copy = @original.duplicate(by: nil, starts_at: "2128-10-31T10:00")
    assert_equal [Time.zone.local(2128, 10, 31, 8), nil], copy.values_at(:sign_up_opens_at, :sign_up_closes_at)
  end

  test "the years of a course move together, and another year stays" do
    {"Curs 2026-2027" => "Curs 2027-2028", "Curs 2025/2026" => "Curs 2026/2027", "Revista 2025" => "Revista 2025", "2026, com el 2019" => "2027, com el 2019"}.each do |title, moved|
      walk = activities(:walk)
      walk.save_draft("ca", seen: walk.reload.newest_edition("ca").mark, by: nil, title:, blocks: [])
      assert_equal moved, walk.duplicate(by: nil, starts_at: "2027-02-09T10:00").newest_edition("ca").title
    end
  end

  test "somebody who has left the board is not responsible for it" do
    assert members(:bernat).remove(by: members(:anna))

    copy = @original.reload.duplicate(by: members(:anna), starts_at: "2128-10-31T15:00")
    assert_equal [members(:anna), nil], [copy.responsible, copy.second_responsible]
  end
end
