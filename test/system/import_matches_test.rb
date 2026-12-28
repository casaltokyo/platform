require "application_system_test_case"
require "support/sheets"

class ImportMatchesSystemTest < ApplicationSystemTestCase
  include InventedSheets

  test "a member joins what is the same with one press, and says that another is not" do
    page.current_window.resize_to 390, 844
    import events: [old_event("botifarrada", "Botifarrada 2026", starts: "2026-03-15T02:00:00Z", ends: "2026-03-15T06:00:00Z"), old_event("taller", "Taller de prova", starts: "2026-05-10T02:00:00Z", ends: "2026-05-10T06:00:00Z")]
    import_activities calendar(2026, {name: "Botifarrada", dates: "15/3", kind: "paid", series: "Botifarrada"}, {name: "Una altra cosa", dates: "10/5", kind: "free"})
    sign_in members(:anna)
    visit gestio_import_matches_path
    click_on "Ajunta les marcades"
    assert_text "Ara són una sola activitat."
    assert_equal "Botifarrada", here("botifarrada").record.series.name

    click_on "«Una altra cosa» és una altra activitat"
    assert_text "No hi ha res per decidir."
    assert Activity.where(id: in_calendar("2026-05-10 una altra cosa").record_id).exists?
  ensure
    page.current_window.resize_to 1280, 900
  end
end
