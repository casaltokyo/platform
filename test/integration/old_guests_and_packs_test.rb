require "test_helper"
require "support/sheets"

# What came from the old site and from the lists of the teachers, in pages that were made for what begins here.
class OldGuestsAndPacksTest < ActionDispatch::IntegrationTest
  include InventedSheets

  setup do
    LegalText.write_missing
    sign_in members(:anna)
  end

  test "a pack that was paid before shows what is left to the board, the teacher and the pupil" do
    contacts(:roger).identities.create! email_address: "roger@example.com"
    line = {email: "elna@example.com", pack: "Paquet de 10 classes particulars", left: "4", bought_on: 1.month.ago.to_date.iso8601, expires_on: 3.months.from_now.to_date.iso8601, teacher: "roger@example.com"}
    in_folder("lessons.tsv" => table(line.keys.map(&:to_s), line), "lessons_totals.tsv" => table(%w[teacher packs left], {teacher: "roger@example.com", packs: "1", left: "4"})) { Sheets::Lessons.new(folder: it).run }
    pack = ImportedRecord.find_by!(source: "lessons").record

    get gestio_lesson_packs_path
    assert_select "#going-on ##{dom_id pack}", /Queden 4 classes de 10/
    get gestio_lesson_pack_path(pack)
    assert_select "#paid-before p", /ja se n'havien fet 6 classes/
    assert_select "#paid-before input[value*='secret=']"
    assert_select "#lessons h2", "Queden 4 classes de 10"
    travel_to pack.expires_on + 31.days do
      sign_in members(:anna)
      get gestio_lesson_pack_path(pack)
      assert_select "#paid-before p"
      assert_select "#paid-before input", 0
    end
    sign_in members(:anna)
    get new_gestio_lesson_pack_stop_path(pack)
    assert_select "#paid-before", /fes-ho a Square/
    assert_select "select", 0
    get gestio_contact_path(contacts(:elna))
    assert_select "##{dom_id pack}", 0

    post gestio_lesson_pack_lessons_path(pack), params: {seen: 4, given_on: 1.week.ago.to_date.iso8601}
    assert_equal 3, pack.reload.left
    link = contacts(:roger).links_to_tasks.create!(task: "lessons", person: "Roger", expires_at: 1.month.from_now, added_by: members(:anna))
    sign_in identities(:elna)
    get account_path
    assert_select "main", /Queden 3 classes de 10/
    sign_in members(:anna)
    [lessons_path(secret: link.secret), lesson_pack_path(secret: pack.secret)].each do |path|
      get path
      assert_select "main", /Queden 3 classes de 10/
    end
    post gestio_lesson_pack_stop_path(pack), params: {seen: pack.mark_to_stop, stop: {because: "pupil", note: "Et tornem els diners a la targeta."}}
    follow_redirect!
    assert_select "main", /amb la teva explicació/
    assert_select "#paid-before"
    assert_select "#paid-before input", 0
    get lesson_pack_path(secret: pack.secret)
    assert_select "main", /s'ha acabat|es va acabar|Acabat/i
    assert_select "main", text: /cap import|No et tornem/, count: 0
  end

  test "whoever signed up in the old site is in the guest list and its file, with what they paid" do
    import events: [old_event("caminada", "Caminada", status: "UPCOMING", starts: "2126-01-09T04:00:00Z", ends: "2126-01-09T07:00:00Z")]
    tickets = [old_ticket(guest: "Ona Prova"), old_ticket("Nens 子供", 2000), old_ticket("Entrada", 1000)]
    import_private event_orders: [old_order("A1", "caminada", tickets:), old_order("A2", "caminada", tickets: [old_ticket("Adult 大人", 0)], payment: nil)], payments: [old_payment("pay-A1", 8000)]
    activity = here("caminada").record

    list = GuestList.new(activity)
    assert_equal [4, []], [list.people.size, list.unpaid]
    rows = GuestList::Spreadsheet.new(list, allergies: false).rows
    assert_equal [[8000, "Pagat (Targeta, a la web antiga)"], [nil, nil], [nil, nil], [0, "Gratis"]], rows.map { it.values_at(9, 10) }
    assert_equal 8000, Activity::Income.new(activity).of_sign_ups

    get gestio_activity_guest_list_path(activity)
    assert_select "main", /Ona Prova/
    assert_select "main", /Compra A2/
    assert_select "main", /Targeta, a la web antiga/
    # Its ticket does not say the age, so it can be a child.
    assert_select "main", /Sense fotos/
  end
end
