require "test_helper"
require "support/sheets"

class ImportMatchesTest < ActionDispatch::IntegrationTest
  include InventedSheets

  setup do
    travel_to Time.zone.local(2026, 12, 28, 12)
    import events: [old_event("botifarrada", "Botifarrada 2026", starts: "2026-03-15T02:00:00Z", ends: "2026-03-15T06:00:00Z"), old_event("taller", "Taller de prova", starts: "2026-05-10T02:00:00Z", ends: "2026-05-10T06:00:00Z")]
    import_activities calendar(2026, {name: "Botifarrada", dates: "15/3", kind: "paid"}, {name: "Una altra cosa", dates: "10/5", kind: "free"})
    @certain, @other = ImportMatch.waiting
    sign_in members(:anna)
  end

  test "what is certain is marked, and the rest has a button each" do
    get gestio_import_matches_path

    assert_select "section[aria-labelledby=certain] input[type=checkbox][checked][value='#{@certain.key_of(@certain.candidates.sole)}']", 1
    assert_select "section[aria-labelledby=others] button[name=same][value='#{@other.key_of(@other.candidates.sole)}']", 1
    assert_select "button[form=apart][name=apart]", 2
  end

  test "the marked ones are joined at once" do
    post gestio_import_matches_path, params: {same: [@certain.key_of(@certain.candidates.sole)]}

    assert_redirected_to gestio_import_matches_path
    assert_equal "Ara són una sola activitat.", flash[:notice]
    assert_equal here("botifarrada").record, in_calendar("2026-03-15 botifarrada").record
  end

  test "one that is another becomes an activity of its own" do
    delete gestio_import_matches_path, params: {apart: @other.key}
    assert_equal "Una altra cosa", in_calendar("2026-05-10 una altra cosa").record.name

    delete gestio_import_matches_path, params: {apart: @other.key}
    assert_equal "Algú ja ho ha decidit.", flash[:alert]
    post gestio_import_matches_path, params: {same: @other.key_of(@other.candidates.sole)}
    assert_match(/no s'ha pogut ajuntar/, flash[:alert])
  end

  test "nothing marked changes nothing, and with nothing to decide the page says so" do
    assert_no_difference(-> { CalendarRow.count }) { post gestio_import_matches_path }
    CalendarRow.delete_all
    get gestio_import_matches_path
    assert_select "main p", "No hi ha res per decidir."
  end

  test "only the board gets there" do
    sign_in identities(:carla)
    get gestio_import_matches_path
    assert_response :not_found
  end

  test "the page of the old site says which dates are not sure" do
    import_activities calendar(2126, {name: "Fora", dates: "1/1", kind: "free"}).merge(calendar(2027, {name: "Botifarrada", dates: "14/3?", kind: "paid"}))
    get gestio_imported_records_path
    assert_select "li", /Botifarrada.*la data tenia un interrogant.*14 de març de 2027/m
  end
end
