require "test_helper"
require "support/sheets"

class SheetLessonsTest < ActiveSupport::TestCase
  include InventedSheets

  LINE = {email: "elna@example.com", pack: "Paquet de 10 classes particulars", left: "4", bought_on: "1/10/2026", expires_on: "1/6/2027", teacher: "roger@example.com"}

  setup do
    travel_to Time.utc(2026, 12, 20, 3)
    contacts(:roger).identities.create! email_address: "roger@example.com"
  end

  test "what is left of a pack can be used here, and nobody hears of it with every part on" do
    counts = nil
    assert_nothing_leaves { counts = bring LINE }

    assert_equal({packs_new: 1, lessons_left: 4}, counts)
    pack = packs.sole
    assert_equal [contacts(:elna), contacts(:roger), 40_000, 10, 4, Date.new(2027, 6, 1), "個人レッスン10回パック"], [pack.contact, pack.teacher, pack.price, pack.lesson_count, pack.left, pack.expires_on, pack.name_ja]
    assert_includes contacts(:roger).taught_packs.to_teach, pack
    assert pack.mark_lesson(given_on: Date.new(2026, 12, 18), seen: 4, by: members(:anna)), pack.errors.full_messages.to_s
    assert_equal 3, pack.left
    assert_empty pack.payments
    assert_not_predicate pack, :can_be_stopped?
    assert_not contacts(:elna).destroy
  end

  test "it comes also while no pack can be offered" do
    Part.where(name: Part::PAID_ONLINE).find_each(&:switch_off)
    assert_predicate LessonPack.missing, :any?
    assert_equal 1, bring(LINE)[:packs_new]
  end

  test "again, it follows the list until something is marked here" do
    bring LINE
    assert_equal({packs_same: 1}, assert_no_difference(-> { LessonPack.count }) { bring LINE })
    assert_equal({packs_changed_there: 1}, bring(LINE.merge(left: "3", expires_on: "1/5/2027")))
    assert_equal [3, Date.new(2027, 5, 1)], packs.sole.then { [it.left, it.expires_on] }

    packs.sole.mark_lesson given_on: Date.current, seen: 3, by: members(:anna)
    assert_equal({packs_changed_here: 1}, bring(LINE))
    assert_equal 2, packs.sole.left
  end

  test "a date that a member has changed stays, and so does one that is over by now" do
    bring LINE
    travel 1.hour
    packs.sole.update! expires_on: Date.new(2027, 7, 1)
    assert_equal({packs_changed_here: 1}, bring(LINE.merge(left: "3")))
    assert_equal [4, Date.new(2027, 7, 1)], packs.sole.then { [it.left, it.expires_on] }

    travel_to Time.utc(2027, 8, 1)
    assert_equal({packs_same: 1}, bring(LINE))
  end

  test "one that was used up does not come, and one that was deleted here does not come back" do
    assert_equal({packs_used_up: 1}, bring(LINE.merge(left: "0", expires_on: "1/11/2026")))
    assert_empty packs

    bring LINE
    packs.sole.destroy!
    [LINE, LINE.merge(expires_on: "1/11/2026")].each { assert_equal({packs_deleted_here: 1}, bring(it)) }
  end

  test "another price or number of lessons than those on sale now can be written" do
    bring LINE.merge(lessons: "8", price: "¥25,000")
    assert_equal [8, 25_000, 4], packs.sole.then { [it.lesson_count, it.price, it.given_before] }

    # It was sold already, whatever the rule for a new one says.
    assert_equal 1, bring(LINE.merge(bought_on: "2/10/2026", price: "55000"))[:packs_new]
  end

  test "everything that cannot be used is said at once, by its line" do
    wrong = {email: "ningu@example.com", pack: "Prova", left: "11", bought_on: "1/1/2027", expires_on: "1/12/2026", teacher: "elna@example.com"}
    wrong.each do |column, value|
      assert_stops(/\Alessons.tsv has something that cannot be used: #{column} in line 2\z/) { bring LINE.merge(column => value) }
    end
    assert_stops(/: email in line 2, 3; left in line 3\z/) { bring LINE.merge(email: nil), LINE.merge(email: "ningu@example.com", left: nil) }
    assert_stops(/\Alessons.tsv has something in line 2, column left, that cannot be read\z/) { bring LINE.merge(left: "quatre") }
    assert_stops(/the same pack twice, in line 2, 3\./) { bring LINE, LINE.merge(email: "ELNA@example.com", left: "2") }
  end

  test "it stops when the teacher says another number" do
    [{teacher: "roger@example.com", packs: "1", left: "5"}, {teacher: "roger@example.com", packs: "2", left: "4"}, {teacher: "roger@example.com", packs: "1"}].each do |said|
      assert_stops(/for the teacher in line 2 of lessons_totals.tsv/) { bring LINE, totals: [said] }
    end
    assert_stops(/one line for each teacher/) { bring LINE, totals: [] }
    assert_stops(/one line for each teacher/) { bring LINE, totals: [{teacher: "roger@example.com", packs: "1", left: "4"}, {teacher: "elna@example.com", packs: "0", left: "0"}] }
  end

  test "two contacts that are joined keep the pack, and it does not come twice" do
    bring LINE
    kept = Contact.create!(name: "Elna Prova")
    Contact::Merge.new(kept, contacts(:elna)).call

    assert_equal [kept], packs.map(&:contact)
    assert_equal({packs_same: 1}, assert_no_difference(-> { LessonPack.count }) { bring LINE })
  end

  private

  def bring(*lines, totals: [{teacher: "roger@example.com", packs: lines.size.to_s, left: lines.sum { it[:left].to_i }.to_s}])
    files = {"lessons.tsv" => table(%w[email pack left bought_on expires_on teacher lessons price], *lines), "lessons_totals.tsv" => table(%w[teacher packs left], *totals)}
    in_folder(files) { Sheets::Lessons.new(folder: it).run }
  end

  def packs = LessonPack.where(id: ImportedRecord.where(source: "lessons").select(:record_id))

  def assert_stops(message, &)
    error = assert_no_difference(-> { LessonPack.count + ImportedRecord.count }) { assert_raises(Wix::Counted::Stopped, &) }
    assert_match message, error.message
    assert_no_match(/@|Prova|Elna|Roger/, error.message)
  end
end
