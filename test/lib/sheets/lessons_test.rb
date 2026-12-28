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
    assert_not contacts(:elna).destroy
  end

  test "a pupil who tried the site before is for good" do
    contacts(:elna).update! test_data: true
    bring LINE

    assert_not contacts(:elna).reload.test_data
  end

  test "a list that is refused changes nobody" do
    contacts(:elna).update! test_data: true
    assert_stops(/email in line 3/) { bring LINE, {**LINE, email: "nobody@example.com"} }

    assert contacts(:elna).reload.test_data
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
    change_day "2027-07-01"
    assert_equal({packs_changed_here: 1}, bring(LINE.merge(left: "3")))
    assert_equal [4, Date.new(2027, 7, 1)], packs.sole.then { [it.left, it.expires_on] }

    travel_to Time.utc(2027, 8, 1)
    assert_equal({packs_changed_here: 1}, bring(LINE.merge(left: "3")))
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
    assert_equal 1, bring(LINE.merge(lessons: "8", price: "¥25,000"), LINE.merge(bought_on: "2/10/2026", price: "55000"))[:packs_new]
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

  test "a line without a pupil is not taken for the pack of somebody who was deleted" do
    bring LINE
    travel_to Time.utc(2027, 8, 1)
    assert contacts(:elna).destroy
    assert_stops(/used: email in line 2\z/) { bring LINE.merge(email: "ningu@example.com", bought_on: "1/7/2027", expires_on: "1/6/2028") }
  end

  test "an empty number in the line of a pack that was changed here stops with its place" do
    bring LINE
    assert packs.sole.mark_lesson(given_on: Date.new(2026, 12, 18), seen: 4, by: members(:anna))
    assert_stops(/something in line 2, column left, that cannot be read\z/) { bring LINE.merge(left: nil) }
  end

  test "it stops when the teacher says another number" do
    [{teacher: "roger@example.com", packs: "1", left: "5"}, {teacher: "roger@example.com", packs: "2", left: "4"}, {teacher: "roger@example.com", packs: "1"}].each do |said|
      assert_stops(/for the teacher in line 2 of lessons_totals.tsv/) { bring LINE, totals: [said] }
    end
    [[], [{teacher: "roger@example.com", packs: "1", left: "4"}] * 2].each { |totals| assert_stops(/one line for each teacher/) { bring LINE, totals: } }
    assert_stops(/one line for each teacher/) { bring LINE, totals: [{teacher: "roger@example.com", packs: "1", left: "4"}, {teacher: "elna@example.com", packs: "0", left: "0"}] }
  end

  test "one that has ended meanwhile can still be corrected, also to none" do
    bring LINE
    assert_stops(/: expires_on in line 2\z/) { bring LINE.merge(expires_on: "1/6/2026") }
    travel_to Time.utc(2027, 8, 1)
    assert_equal({packs_changed_there: 1}, bring(LINE.merge(left: "3")))
    assert_equal({packs_changed_there: 1}, bring(LINE.merge(left: "0")))
    assert_equal 0, packs.sole.left
  end

  test "another day or address for a pack that is here stops, unless its old line says that nothing is left" do
    Identity.create! email_address: "elna.b@example.com", contact: contacts(:elna)
    bring LINE
    [{bought_on: "2/10/2026"}, {email: "elna.b@example.com"}].each do |other|
      assert_stops(/: bought_on in line 2; email in line 2\z/) { bring LINE.merge(other) }
    end
    assert_equal({packs_changed_there: 1, packs_new: 1, lessons_left: 4}, bring(LINE.merge(left: "0"), LINE.merge(bought_on: "2/10/2026")))
    assert_equal [0, 4], packs.map(&:left).sort
    # The line of one that is used up can go.
    assert_equal({packs_same: 1, packs_new: 1, lessons_left: 5}, bring(LINE.merge(bought_on: "2/10/2026"), LINE.merge(bought_on: "3/10/2026", left: "5")))
  end

  test "of two kinds with one name, the lessons or the price say which" do
    PackOffer.create! name_ca: LINE[:pack], name_ja: "Prova", lesson_count: 8, price: 30_000, weeks: 8
    assert_stops(/: pack in line 2\z/) { bring LINE }
    bring LINE.merge(lessons: "8", price: "28000")
    assert_equal [8, 28_000], packs.sole.then { [it.lesson_count, it.price] }
  end

  test "what is invented is marked, and the pack is in the language of the pupil" do
    contacts(:elna).update! language: "ja"
    bring LINE, test_data: true
    assert_equal [true, true, "ja"], [packs.sole.test_data, ImportedRecord.find_by!(source: "lessons").test_data, packs.sole.language]
  end

  test "a member ends one without giving anything back from here" do
    bring LINE
    pack = packs.sole
    assert_not pack.stop(by: members(:anna), seen: pack.mark_to_stop, because: "casal", number: 4)
    assert_match(/Escriu per què/, pack.errors.full_messages.sole)
    assert_no_difference(-> { Refund.count }) { assert pack.stop(by: members(:anna), seen: pack.mark_to_stop, because: "casal", number: 4, note: "Prova") }
    assert_equal ["stopped", nil], [pack.reload.state, pack.refund_of_stop]
    assert_equal({packs_changed_here: 1}, bring(LINE.merge(left: "3")))
    assert_equal 4, pack.reload.left
    assert_equal 1, bring(LINE.merge(bought_on: "2/10/2026"))[:packs_new]
    mail = LessonPackMailer.with(lesson_pack: pack, refund: nil).stopped
    [mail.text_part, mail.html_part].each do |part|
      assert_match(/Prova/, part.body.decoded)
      assert_no_match(/cap import/, part.body.decoded)
    end
  end

  test "two contacts that are joined keep the pack, and it does not come twice" do
    bring LINE
    kept = Contact.create!(name: "Elna Prova")
    Contact::Merge.new(kept, contacts(:elna)).call

    assert_equal [kept], packs.map(&:contact)
    assert_equal({packs_same: 1}, assert_no_difference(-> { LessonPack.count }) { bring LINE })
    travel 1.hour
    packs.sole.touch
    assert_equal({packs_changed_there: 1}, bring(LINE.merge(left: "3")))
  end

  private

  def change_day(day)
    pack = packs.sole
    assert pack.save_settings({expires_on: day, teacher_id: pack.teacher_id}, read: pack.settings_read, by: members(:anna))
  end

  def bring(*lines, test_data: false, totals: [{teacher: "roger@example.com", packs: lines.size.to_s, left: lines.sum { it[:left].to_i }.to_s}])
    files = {"lessons.tsv" => table(%w[email pack left bought_on expires_on teacher lessons price], *lines), "lessons_totals.tsv" => table(%w[teacher packs left], *totals)}
    in_folder(files) { Sheets::Lessons.new(folder: it, test_data:).run }
  end

  def packs = LessonPack.where(id: ImportedRecord.where(source: "lessons").select(:record_id))

  def assert_stops(message, &)
    error = assert_no_difference(-> { LessonPack.count + ImportedRecord.count }) { assert_raises(Wix::Counted::Stopped, &) }
    assert_match message, error.message
    assert_no_match(/@|Prova|Elna|Roger/, error.message)
  end
end
