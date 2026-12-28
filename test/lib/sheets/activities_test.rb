require "test_helper"
require "support/sheets"

class SheetActivitiesTest < ActiveSupport::TestCase
  include InventedSheets

  SHEET = {name: "Botifarrada", dates: "14/3", kind: "paid", series: "Botifarrada", time: "11:00-15:00"}

  # Notes are only for what is still to come.
  setup { travel_to Time.zone.local(2026, 12, 28, 12) }

  test "each date of a line becomes an activity that only the board sees" do
    counts = import_activities calendar(2027, SHEET.merge(dates: "14/3, 15/11"), {name: "Reunió de prova", dates: "3/2", kind: "internal", time: "19:00-20:30"})

    march = in_calendar("2027-03-14 botifarrada").record
    assert_equal ["Botifarrada", "paid", "tentative", Time.zone.local(2027, 3, 14, 11), Time.zone.local(2027, 3, 14, 15), nil], [march.name, march.kind_name, march.phase, march.starts_at, march.ends_at, march.announced_at]
    assert_equal ["/activitats/botifarrada-2027", nil], [march.path, in_calendar("2027-02-03 reunio de prova").record.path]
    assert_equal [march, in_calendar("2027-11-15 botifarrada").record], Series.find_by!(name: "Botifarrada").activities.order(:starts_at)
    assert_not_includes TextReading.owners, march
    assert_equal [3, 3, 0], counts.values_at(:lines_of_calendars, :activities_new, :waiting_for_a_member)
  end

  test "a date with a question mark is tentative, and the board is told while it is to come" do
    import_activities calendar(2126, SHEET).merge(calendar(2027, SHEET.merge(dates: "14/3?"))).merge(calendar(2025, SHEET.merge(dates: "9/11 ?", time: nil)))

    row = in_calendar("2027-03-14 botifarrada")
    assert_equal ["tentative", [{"reason" => "date_unsure", "detail" => "14 de març de 2027"}]], [row.record.phase, row.notes]
    assert_nil in_calendar("2025-11-09 botifarrada").notes
    assert_not ImportedRecord.exists?(outside_id: "2126-03-14 botifarrada")
  end

  test "without its hours it lasts the whole day, and the board is told" do
    import_activities calendar(2027, SHEET.merge(time: nil))
    assert_equal [%w[hours_missing], "00:00", "23:59"], in_calendar("2027-03-14 botifarrada").then { |row| [row.notes.pluck("reason"), *[row.record.starts_at, row.record.ends_at].map { it.strftime("%H:%M") }] }
  end

  test "it brings from October of 2025 to the end of 2027, and counts what has no day" do
    counts = import_activities calendar(2025, SHEET.merge(dates: "30/9; 1/10; ?")).merge(calendar(2027, SHEET.merge(dates: "31/12, ?/11"))).merge(calendar(2028, SHEET.merge(dates: "1/1")))
    assert_equal [%w[2025-10-01 2027-12-31], 2, 2], [ImportedRecord.where(source: "calendar").pluck(:outside_id).map { it.split.first }.sort, *counts.values_at(:lines_out_other_years, :dates_without_a_day)]
  end

  test "a session of the Patufets that both sheets have is one, and one that was called off is cancelled" do
    import_activities calendar(2026, {name: "Casal Patufet", dates: "18/1, 8/2, 12/7", kind: "session"}).merge(sessions({date: "18/1/2026", time: "10:30-12:30"}, {date: "8/2/2026", time: "10:30-12:30", cancelled: "Sí"}))

    rows = ImportedRecord.where(source: "calendar").order(:outside_id)
    assert_equal ["2026-01-18 patufets", "2026-02-08 patufets", "2026-07-12 casal patufet"], rows.map(&:outside_id)
    assert_equal [false, true, false], rows.map { it.record.cancelled? }
    assert_equal ["session", "Patufets"], rows.first.record.then { [it.kind_name, it.series.name] }
  end

  test "the sessions of the Patufets are in the term of their date, and no other session is" do
    spring = Term.create!(season: "spring", year: 2026)
    import_activities calendar(2026, {name: "Casal Patufet", dates: "5/7", kind: "session"}, {name: "Club de lectura", dates: "6/7", kind: "session"}, {name: "Reunió dels Patufets", dates: "7/7", kind: "internal"})
      .merge(sessions({date: "31/3/2026"}, {date: "1/4/2026"}, {date: "28/6/2026"}, {date: "20/12/2026"}))

    terms = ImportedRecord.where(source: "calendar").order(:outside_id).map { it.record.term }
    assert_equal [%w[winter 2026], %w[spring 2026], %w[spring 2026], %w[summer 2026], nil, nil, %w[autumn 2026]], terms.map { it && [it.season, it.year.to_s] }
    assert_equal [spring], terms[1..2].uniq
  end

  test "a session that a member has put in another term stays there" do
    import_activities sessions({date: "20/9/2026"})
    autumn = Term.create!(season: "autumn", year: 2026)
    in_calendar("2026-09-20 patufets").record.update! term: autumn
    import_activities sessions({date: "20/9/2026", time: "10:30-12:30"})
    assert_equal autumn, in_calendar("2026-09-20 patufets").record.term
  end

  test "a second import creates nothing, and says what changed in the sheet" do
    import_activities calendar(2027, SHEET)
    assert_no_difference(-> { Activity.count + ImportedRecord.count + Series.count }) { assert_equal [0, 1], import_activities(calendar(2027, SHEET)).values_at(:activities_new, :activities_same) }

    import_activities calendar(2027, SHEET.merge(time: "12:00-16:00"))
    row = in_calendar("2027-03-14 botifarrada")
    assert_equal [%w[calendar_changed], 11], [row.notes.pluck("reason"), row.record.starts_at.hour]
  end

  test "a line that still waits is read again, and goes when it has left the sheet" do
    import events: [old_event("botifarrada", "Botifarrada 2027", status: "UPCOMING", starts: "2027-03-14T02:00:00Z", ends: "2027-03-14T06:00:00Z")]
    import_activities calendar(2027, SHEET)
    assert_no_difference(-> { [Activity, CalendarRow].sum(&:count) }) { import_activities calendar(2027, SHEET.merge(time: "12:00-16:00")) }
    assert_equal 12, CalendarRow.sole.starts_at.hour

    import_activities calendar(2026, SHEET)
    assert_equal 1, CalendarRow.count { it.starts_at.year == 2027 }
    import_activities calendar(2027, SHEET.merge(name: "Sopar", dates: "1/9"))
    assert_equal 0, CalendarRow.count { it.starts_at.year == 2027 }
  end

  test "a line with another day waits as the activity that it was, and says so once it is joined" do
    import_activities calendar(2027, SHEET, SHEET.merge(name: "Sopar", dates: "1/9"))
    activity = in_calendar("2027-03-14 botifarrada").record
    counts = assert_no_difference(-> { Activity.count }) { import_activities calendar(2027, SHEET.merge(dates: "21/3"), SHEET.merge(name: "Sopar", dates: "1/9")) }

    assert_equal [1, 1], counts.values_at(:activities_gone_from_there, :waiting_for_a_member)
    assert_equal [%w[calendar_gone]], activity.imported_records.map { it.notes.pluck("reason") }
    match = ImportMatch.waiting.sole
    assert_not_predicate match, :certain?
    assert ImportMatch.join(match.key_of(match.candidates.sole))
    assert_equal [activity, [{"reason" => "calendar_changed", "detail" => "21 de març de 2027"}]], in_calendar("2027-03-21 botifarrada").then { [it.record, it.notes] }
    assert_equal 1, activity.imported_records.count
    assert_not_includes import_activities(calendar(2027, SHEET.merge(dates: "21/3"), SHEET.merge(name: "Sopar", dates: "1/9"))), :activities_gone_from_there
  end

  test "one that was deleted here does not come back" do
    import_activities calendar(2027, SHEET)
    in_calendar("2027-03-14 botifarrada").record.destroy!
    assert_equal 1, assert_no_difference(-> { Activity.count }) { import_activities calendar(2027, SHEET) }[:activities_deleted_here]
  end

  test "nothing leaves with every part on, and a manual gives no task" do
    manual = Manual.create!(series: series(:chestnut_party))
    manual.manual_tasks.create! name: "Comprar castanyes", days_before: 7
    GoogleCalendar.ask
    assert_nothing_leaves(calendars: true) { import_activities calendar(2027, SHEET.merge(series: "Castanyada")) }
    assert_equal series(:chestnut_party), in_calendar("2027-03-14 botifarrada").record.series
  end

  test "what cannot be read is named by its line and column, and nothing is kept" do
    {dates: "31/2", kind: "festa", time: "15:00-11:00", name: nil}.each do |column, wrong|
      assert_nothing_kept(/\A2027.tsv has something in line 3, column #{column}, that cannot be read\z/) { import_activities calendar(2027, SHEET, SHEET.merge(:dates => "1/5", column => wrong)) }
    end
    assert_nothing_kept(/\A2027.tsv has something in line 2 that does not fit: name\z/) { import_activities calendar(2027, SHEET.merge(name: "a" * 201)) }
    assert_nothing_kept(/\AThe sheets have 1 activities twice on one day\z/) { import_activities calendar(2027, SHEET, SHEET) }
    assert_nothing_kept(/\AA file of calendar\/ has no year as its name\z/) { import_activities calendar("bo", SHEET) }
  end

  private

  def assert_nothing_kept(message, &)
    error = assert_no_difference(-> { Activity.count + ImportedRecord.count + CalendarRow.count }) { assert_raises(Wix::Counted::Stopped, &) }
    assert_match message, error.message
  end
end
