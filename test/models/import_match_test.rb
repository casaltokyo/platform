require "test_helper"
require "support/sheets"

class ImportMatchTest < ActiveSupport::TestCase
  include InventedSheets

  EVENT = {starts: "2026-03-15T02:00:00Z", ends: "2026-03-15T06:00:00Z"}
  LINE = {name: "Botifarrada i Carnestoltes", dates: "15/3", kind: "paid", series: "Botifarrada"}

  test "a line of the sheet with the name and day of an event is that one, once a member says so" do
    import events: [old_event("botifarrada", "Botifarrada 2026", **EVENT)]
    counts = assert_no_difference(-> { Activity.count }) { import_activities calendar(2026, LINE) }
    assert_equal [0, 1], counts.values_at(:activities_new, :waiting_for_a_member)

    match = ImportMatch.waiting.sole
    assert_predicate match, :certain?
    assert ImportMatch.join(match.key_of(match.candidates.sole))

    activity = here("botifarrada").record
    assert_equal ["Botifarrada", "Botifarrada 2026", Time.utc(2026, 3, 15, 2)], [activity.series.name, activity.name, activity.starts_at]
    assert_equal activity, in_calendar("2026-03-15 botifarrada i carnestoltes").record
    assert_equal [1, 0], assert_no_difference(-> { Activity.count }) { import_activities calendar(2026, LINE) }.values_at(:activities_same, :waiting_for_a_member)
  end

  test "another name on that day, or that name on another, is only a proposal" do
    import events: [old_event("botifarrada", "Botifarrada 2026", **EVENT)]
    import_activities calendar(2026, LINE.merge(name: "Taller de prova"), LINE.merge(dates: "22/3"), LINE.merge(dates: "22/5"), LINE.merge(name: "Reunió", kind: "internal"))

    assert_equal ["Taller de prova", "Botifarrada i Carnestoltes"], ImportMatch.waiting.map(&:name)
    assert ImportMatch.waiting.none?(&:certain?)
    assert ImportMatch.keep_apart(ImportMatch.waiting.first.key, by: members(:anna))
    assert_equal "Taller de prova", in_calendar("2026-03-15 taller de prova").record.name
    assert_equal ["Botifarrada i Carnestoltes"], ImportMatch.waiting.map(&:name)
  end

  test "the sessions of a series are not each other" do
    import events: [old_event("patufets", "Casal Patufet", starts: "2026-05-31T01:30:00Z", ends: "2026-05-31T03:30:00Z")]
    import_activities sessions({date: "31/5/2026", time: "10:30-12:30"}, {date: "14/6/2026", time: "10:30-12:30", name: "Patufet"})

    # The two names are not one word, so the day alone proposes it.
    assert_equal ["Patufets"], ImportMatch.waiting.map(&:name)
    match = ImportMatch.waiting.sole
    assert ImportMatch.join(match.key_of(match.candidates.sole))
    assert_equal %w[session Patufets], here("patufets").record.then { [it.kind_name, it.series.name] }
  end

  test "an activity that has a line already is offered to no other" do
    import events: [old_event("botifarrada", "Botifarrada 2026", **EVENT)]
    import_activities calendar(2026, LINE, LINE.merge(name: "Botifarrada"))
    first, second = ImportMatch.waiting
    # Which of the two it is, only a member knows.
    assert_equal [false, false], [first, second].map(&:certain?)

    assert ImportMatch.join(first.key_of(first.candidates.sole))
    assert_not ImportMatch.join(second.key_of(second.candidates.sole))
    assert_not ImportMatch.join(first.key_of(first.candidates.sole))
    assert_empty ImportMatch.waiting.sole.candidates
  end

  test "an event brings its page, guests and addresses to the activity of the board, and later imports find that one" do
    own = own_activity(series: series(:chestnut_party), places: 30)
    event = old_event("botifarrada", "Botifarrada 2026", **EVENT)
    import events: [event]
    import_private event_orders: [old_order("A1", "botifarrada")], payments: [old_payment("pay-A1")]
    old = here("botifarrada").record
    MenuEntry.create! area: "menu", name_ca: "Festa", name_ja: "Festa", link: old.path

    match = ImportMatch.waiting.sole
    assert_predicate match, :certain?
    address = old.path
    assert_difference(-> { Activity.count }, -1) { assert ImportMatch.join(match.key_of(match.candidates.sole)) }

    own.reload
    assert_equal [own], [here("botifarrada").record, there(:order, "A1").activity].uniq
    assert_equal ["recap", true, series(:chestnut_party), 30], [own.phase, own.visible?, own.series, own.places]
    assert_equal ["Botifarrada 2026", "Botifarrada de prova"], [own.live_edition("ca").name, own.draft_edition("ca").name]
    assert_equal [address, own], [own.path, Address.find_by!(path: "/event-details/botifarrada").owner]
    assert_predicate MenuEntry.find_by!(link: address), :leads_somewhere?

    counts = assert_no_difference(-> { Activity.count }) { import events: [event.merge("title" => "Botifarrada, 2026")] }
    assert_equal [1, 0], [counts[:changed_on_both_sides], counts[:new]]
    assert_empty ImportMatch.waiting
  end

  test "without a text of ours, a later import updates the text that came along" do
    own = own_activity
    own.editions.destroy_all
    own.save_draft "ja", seen: nil, by: nil, title: "Botifarrada", blocks: []
    event = old_event("botifarrada", "Botifarrada 2026", **EVENT)
    import events: [event]
    assert ImportMatch.join(ImportMatch.waiting.sole.then { it.key_of(it.candidates.sole) })

    assert_equal 1, import(events: [event.merge("title" => "Botifarrada, 2026")])[:changed]
    assert_equal "Botifarrada, 2026", own.reload.draft_edition("ca").name
  end

  test "two public texts leave ours, and a member can take the other" do
    own = own_activity
    own.enter "save_the_date", by: members(:anna)
    path = own.path
    import events: [old_event("botifarrada", "Botifarrada 2026", paragraph("De la web antiga"), **EVENT)]
    old_path = here("botifarrada").record.path
    assert ImportMatch.join(ImportMatch.waiting.sole.then { it.key_of(it.candidates.sole) })

    row = here("botifarrada")
    assert_equal ["Botifarrada de prova", path], own.reload.then { [it.live_edition("ca").name, it.path] }
    assert_equal ["former", own], Address.find_by!(path: old_path).then { [it.kind, it.owner] }
    assert row.take_theirs(by: members(:anna), seen: row.edition.mark, digest: row.text_digest)
    assert_equal "De la web antiga", own.reload.draft_edition("ca").blocks.sole.words
  end

  test "two that are not the same are not asked about again" do
    own = own_activity
    import events: [old_event("botifarrada", "Botifarrada 2026", **EVENT)]
    assert ImportMatch.keep_apart(ImportMatch.waiting.sole.key, by: members(:anna))

    import events: [old_event("botifarrada", "Botifarrada 2026", **EVENT)]
    assert_empty ImportMatch.waiting
    assert_equal members(:anna), own.activity_pairs.sole.apart_by
    own.destroy!
  end

  test "one that has its event is not offered another" do
    own = own_activity
    import events: %w[a b].map { old_event(it, "Botifarrada #{it}", **EVENT) }
    first, = ImportMatch.waiting
    assert_equal 2, own.activity_pairs.waiting.count
    assert ImportMatch.join(first.key_of(first.candidates.sole))
    assert_empty ImportMatch.waiting
  end

  test "a line of the board alone leaves the addresses of a page that is not public yet" do
    import events: [old_event("botifarrada", "Botifarrada 2026", **EVENT)]
    old = here("botifarrada").record
    old.update_columns announced_at: nil, phase: "tentative"
    addresses = old.addresses.map(&:path).sort
    assert_operator addresses.size, :>, 1
    import_activities calendar(2026, LINE.merge(kind: "internal"))
    assert ImportMatch.join(ImportMatch.waiting.sole.then { it.key_of(it.candidates.sole) })

    assert_equal ["paid", addresses], old.reload.then { [it.kind_name, it.addresses.map(&:path).sort] }
  end

  test "a line that is another is not asked about again" do
    event = old_event("botifarrada", "Botifarrada 2026", **EVENT)
    import events: [event]
    import_activities calendar(2026, LINE)
    assert ImportMatch.keep_apart(ImportMatch.waiting.sole.key, by: members(:anna))

    import events: [event]
    assert_equal 0, import_activities(calendar(2026, LINE))[:waiting_for_a_member]
    assert_equal [here("botifarrada").record, members(:anna)], ActivityPair.sole.then { [it.old, it.apart_by] }
  end

  test "a pair whose two activities have each a line by now is offered no more, and cannot be joined" do
    own = own_activity
    import events: [old_event("botifarrada", "Botifarrada 2026", **EVENT)]
    match = ImportMatch.waiting.sole
    [own, here("botifarrada").record].each { |activity| ImportedRecord.create! source: "calendar", outside_id: "line of #{activity.id}", record: activity, language: "ca" }

    assert_empty ImportMatch.waiting
    assert_no_difference(-> { Activity.count }) { assert_not ImportMatch.join(match.key_of(match.candidates.sole)) }
  end

  test "a line that a member keeps apart takes nothing from the manual of its series, and goes to the calendars" do
    travel_to Time.zone.local(2027, 1, 10, 12)
    Manual.create!(series: series(:chestnut_party)).manual_tasks.create! name: "Comprar castanyes", days_before: 7
    import events: [old_event("castanyada", "Castanyada", status: "UPCOMING", starts: "2027-03-14T02:00:00Z", ends: "2027-03-14T06:00:00Z")]
    import_activities calendar(2027, {name: "Castanyada", dates: "14/3", kind: "paid", series: "Castanyada"})
    GoogleCalendar.delete_all
    assert_no_difference(-> { Task.count }) { assert ImportMatch.keep_apart(ImportMatch.waiting.sole.key, by: members(:anna)) }
    assert_equal [series(:chestnut_party), 2], [in_calendar("2027-03-14 castanyada").record.series, GoogleCalendar.pending.count]
  end

  test "of two old ones with one name and day none is marked" do
    own_activity
    import events: %w[a b].map { old_event(it, "Botifarrada #{it}", **EVENT) }
    assert_equal [false, false], ImportMatch.waiting.map(&:certain?)
  end

  test "a whole day from the sheet takes the hours of the old site" do
    travel_to Time.utc(2026, 3, 1)
    import_activities calendar(2026, LINE)
    own = in_calendar("2026-03-15 botifarrada i carnestoltes").record
    import events: [old_event("botifarrada", "Botifarrada 2026", status: "UPCOMING", **EVENT)]
    assert ImportMatch.join(ImportMatch.waiting.sole.then { it.key_of(it.candidates.sole) })

    assert_equal [Time.utc(2026, 3, 15, 2), Time.utc(2026, 3, 15, 6), nil], own.reload.then { [it.starts_at, it.ends_at, it.moved_at] }
    assert_nil in_calendar("2026-03-15 botifarrada i carnestoltes").notes
  end

  test "with another hour of the board, whoever signed up there finds that it was moved" do
    own = own_activity(ends_at: Time.utc(2026, 3, 15, 7))
    import events: [old_event("botifarrada", "Botifarrada 2026", **EVENT)]
    assert ImportMatch.join(ImportMatch.waiting.sole.then { it.key_of(it.candidates.sole) })

    assert_equal [Time.utc(2026, 3, 15, 7), true], own.reload.then { [it.ends_at, it.moved_at.present?] }
  end

  test "whoever signed up there hears of another hour or place, and of nothing that was only missing here" do
    {{} => 0, {starts_at: Time.utc(2126, 3, 15, 1)} => 1, {venue: Venue.first} => 1}.each do |ours, notices|
      ApplicationRecord.transaction(requires_new: true) do
        own_activity(starts_at: Time.utc(2126, 3, 15, 2), ends_at: Time.utc(2126, 3, 15, 6), **ours)
        import events: [old_event("botifarrada", "Botifarrada 2126", status: "UPCOMING", location: {name: "Sala inventada", address: {formattedAddress: "1-1 Prova"}}, starts: "2126-03-15T02:00:00Z", ends: "2126-03-15T06:00:00Z")]
        import_private event_orders: [old_order("A1", "botifarrada")], payments: [old_payment("pay-A1")]
        assert_difference(-> { GuestNotice.change.count } => notices, -> { Task.where(kind: GuestNotice::TASK).count } => notices) do
          assert ImportMatch.join(ImportMatch.waiting.sole.then { it.key_of(it.candidates.sole) })
        end
        assert_equal notices, there(:order, "A1").moved? ? 1 : 0
        raise ActiveRecord::Rollback
      end
    end
  end

  test "the notice for guests of the old site is real, also when ours was invented" do
    own_activity(starts_at: Time.utc(2126, 3, 15, 1), ends_at: Time.utc(2126, 3, 15, 6), test_data: true)
    import events: [old_event("botifarrada", "Botifarrada 2126", status: "UPCOMING", starts: "2126-03-15T02:00:00Z", ends: "2126-03-15T06:00:00Z")]
    import_private event_orders: [old_order("A1", "botifarrada")], payments: [old_payment("pay-A1")]
    before = GuestNotice.change.ids
    assert ImportMatch.join(ImportMatch.waiting.sole.then { it.key_of(it.candidates.sole) })
    assert_equal [false], GuestNotice.change.where.not(id: before).map(&:test_data)
  end

  test "guests of one that was called off there are not told again" do
    own = own_activity(starts_at: Time.utc(2126, 3, 15, 2), ends_at: Time.utc(2126, 3, 15, 6))
    import events: [old_event("botifarrada", "Botifarrada 2126", status: "CANCELED", starts: "2126-03-15T02:00:00Z", ends: "2126-03-15T06:00:00Z")]
    import_private event_orders: [old_order("A1", "botifarrada")], payments: [old_payment("pay-A1")]
    assert_no_difference(-> { GuestNotice.count + Task.count }) { assert ImportMatch.join(ImportMatch.waiting.sole.then { it.key_of(it.candidates.sole) }) }
    assert_predicate own.reload, :cancelled?
  end

  test "whoever counted on one of the two hears that the other was called off" do
    [["CANCELED", nil], ["UPCOMING", 1.day.ago]].each do |status, cancelled_at|
      ApplicationRecord.transaction(requires_new: true) do
        own = own_activity(starts_at: Time.utc(2126, 3, 15, 2), ends_at: Time.utc(2126, 3, 15, 6), cancelled_at:)
        import events: [old_event("botifarrada", "Botifarrada 2126", status:, starts: "2126-03-15T02:00:00Z", ends: "2126-03-15T06:00:00Z")]
        import_private event_orders: [old_order("A1", "botifarrada")], payments: [old_payment("pay-A1")]
        there(:order, "A1").update_columns(state: "confirmed", cancelled_at: nil, activity_id: own.id) unless cancelled_at
        assert_difference(-> { GuestNotice.cancellation.count } => 1, -> { Task.where(kind: GuestNotice::TASK).count } => 1) do
          assert ImportMatch.join(ImportMatch.waiting.sole.then { it.key_of(it.candidates.sole) })
        end
        assert_equal [there(:order, "A1")], own.guest_notices.cancellation.sole.recipients.to_a
        raise ActiveRecord::Rollback
      end
    end
  end

  test "one that was called off there is called off here, and an internal one gets the kind of the page" do
    own = own_activity(kind_name: "internal")
    import events: [old_event("botifarrada", "Botifarrada 2026", status: "CANCELED", **EVENT)]
    old = here("botifarrada").record
    assert_predicate old, :cancelled?
    assert ImportMatch.join(ImportMatch.waiting.sole.then { it.key_of(it.candidates.sole) })

    assert_equal [true, old.kind_name, old.phase], own.reload.then { [it.cancelled?, it.kind_name, it.phase] }
  end

  test "a session of the old site gets the term of its line, or that of the activity that it joins" do
    line = {name: "Casal Patufet", dates: "15/3", kind: "session", series: "Patufets"}
    import events: [old_event("patufets", "Casal Patufet", **EVENT)]
    import_activities calendar(2026, line)
    assert ImportMatch.join(ImportMatch.waiting.sole.then { it.key_of(it.candidates.sole) })
    winter = Term.find_by!(season: "winter", year: 2026)
    assert_equal ["session", winter], here("patufets").record.then { [it.kind_name, it.term] }

    own = own_activity(kind_name: "session", starts_at: Time.utc(2026, 3, 22, 2), ends_at: Time.utc(2026, 3, 22, 6))
    old = own_activity(kind_name: "session", starts_at: Time.utc(2026, 3, 22, 2), ends_at: Time.utc(2026, 3, 22, 6), term: winter)
    assert Activity::Joining.new(own, old).call
    assert_equal winter, own.reload.term
  end

  test "a line that was called off says so to whoever joins it" do
    import events: [old_event("botifarrada", "Botifarrada 2026", **EVENT)]
    import_activities calendar(2026, LINE.merge(dates: nil, cancelled: "15/3"))
    assert ImportMatch.join(ImportMatch.waiting.sole.then { it.key_of(it.candidates.sole) })

    assert_equal [%w[calendar_changed], false], in_calendar("2026-03-15 botifarrada i carnestoltes").then { [it.notes.pluck("reason"), it.record.cancelled?] }
  end

  test "what was decided meanwhile stays decided" do
    own_activity
    import events: [old_event("botifarrada", "Botifarrada 2026", **EVENT)]
    match = ImportMatch.waiting.sole
    key = match.key_of(match.candidates.sole)
    assert ImportMatch.keep_apart(match.key, by: members(:anna))

    assert_no_difference(-> { Activity.count }) { assert_not ImportMatch.join(key) }
    assert_not ImportMatch.keep_apart(match.key, by: members(:bernat))
    assert_equal members(:anna), match.subject.reload.apart_by
  end

  test "a text that is hidden does not become public with ours, and a member can choose it" do
    own = own_activity
    own.editions.destroy_all
    own.save_draft "ja", seen: nil, by: nil, title: "Botifarrada", blocks: [{kind: "text", body: "<p>Nostre</p>"}]
    own.enter "save_the_date", by: members(:anna)
    import events: [old_event("botifarrada", "Botifarrada 2026", paragraph("Amagat"), **EVENT)]
    here("botifarrada").record.update! hidden_at: Time.current
    assert ImportMatch.join(ImportMatch.waiting.sole.then { it.key_of(it.candidates.sole) })

    own.reload
    assert_predicate own, :visible?
    assert_equal ["ja"], own.live_editions.map(&:language)
    assert_includes here("botifarrada").theirs.to_json, "Amagat"
  end

  test "when both have prices neither is lost" do
    own = own_activity
    import events: [old_event("botifarrada", "Botifarrada 2026", **EVENT)]
    [own, here("botifarrada").record].each { it.rates.create! category: "adult", price: 100 }

    assert_no_difference(-> { Activity.count + Rate.count }) { assert_not ImportMatch.join(ImportMatch.waiting.sole.then { it.key_of(it.candidates.sole) }) }
  end

  test "when both have a report of how it went neither is lost" do
    own = own_activity
    import events: [old_event("botifarrada", "Botifarrada 2026", **EVENT)]
    [own, here("botifarrada").record].each { Recap.create!(activity: it, adults: 1, minors: 0, infants: 0, report: "a" * 400) }

    assert_no_difference(-> { Activity.count + Recap.count }) { assert_not ImportMatch.join(ImportMatch.waiting.sole.then { it.key_of(it.candidates.sole) }) }
  end

  test "what hangs on the old one moves, once where there can be only one" do
    own = own_activity
    import events: [old_event("botifarrada", "Botifarrada 2026", **EVENT)]
    old = here("botifarrada").record
    [own, old].each { Task.ask "Prova", kind: "recap", about: it }
    [own, old].each { it.text_readings.create! language: "ca", reading: it.newest_edition("ca").reading }
    old.update_columns venue_id: Venue.first.id
    old.budget_lines.create! name: "Carn", price: 100
    issue = NewsletterIssue.create!
    issue.save_draft "ca", seen: nil, by: nil, title: "Butlletí", blocks: [{kind: "activity_card", activity_id: old.id}]
    old.expenses << expenses(:cups)
    assert ImportMatch.join(ImportMatch.waiting.sole.then { it.key_of(it.candidates.sole) })

    own.reload
    assert_equal [1, 1, ["Carn"], [expenses(:cups)]], [own.tasks.count, own.text_readings.count, own.budget_lines.map(&:name), own.expenses.to_a]
    assert_equal own.id, issue.reload.draft_edition("ca").blocks.sole.activity_id
    assert_equal [Venue.first, nil], [own.venue, own.moved_at]
  end

  test "everything that an activity has knows how to move" do
    assert_equal %i[board_notices bookings budget_lines corrections donations expenses guest_exports guest_notices imported_records lesson_packs other_incomes personal_links photo_checks rates sheet_links shopping_items social_posts suppliers tasks text_readings ticket_codes translation_requests], Activity::Joining.moved.sort
    # Only one of the board can be a course.
    assert_equal %i[album course_decision drive_folder grant_sample last_save recap], (Activity.reflect_on_all_associations(:has_one).map(&:name) - %i[current_address]).sort
  end

  private

  def own_activity(**)
    Activity.create!(kind_name: "paid", starts_at: Time.utc(2026, 3, 15, 2), ends_at: Time.utc(2026, 3, 15, 6), **).tap do
      it.save_draft "ca", seen: nil, by: nil, title: "Botifarrada de prova", blocks: [{kind: "text", body: "<p>Nostre</p>"}]
      it.give_address
    end
  end
end
