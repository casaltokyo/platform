require "application_system_test_case"
require "support/forgery_protection"
require "support/sample_plans"

class ManualSystemTest < ApplicationSystemTestCase
  include ForgeryProtection
  include SamplePlans

  setup { sign_in members(:anna) }

  test "this year's activity comes from the manual, and its tasks are done with one tap" do
    year = Date.current.year + 1
    dinner_on "#{year - 1}-01-02T18:00"
    protect_from_forgery do
      visit gestio_root_path
      open_from_menu "Activitats", "Manuals"
      click_on "Sopar d'hivern"
      find_field("Quan comença").set Time.zone.local(year, 12, 12, 18)
      click_on "Crea l'activitat"
      assert_text "Ja tens l'activitat, amb les seves tasques"

      click_on "Marca com a feta: Fer el brou"
      assert_text "Feta: «Fer el brou»."
      assert_no_selector "main section li", text: "Fer el brou"
      find("summary", text: "Fetes (1)").click
      click_on "Encara no està feta: Fer el brou"
      assert_selector "main section li", text: "Fer el brou"

      click_on "Me la quedo: Donar les gràcies"
      assert_selector "main section li", text: /Donar les gràcies.*Anna Prova/m
      assert_equal members(:anna), Activity.last.tasks.find_by!(name: "Donar les gràcies").responsible
    end
  end

  test "the page stays where it was after a tap" do
    activity = activities(:chestnuts)
    30.times { activity.tasks.create! name: "Tasca #{it}", due_on: activity.starts_at.to_date }
    visit gestio_activity_tasks_path(activity)
    scroll_to find("li", text: "Tasca 25")
    before = evaluate_script("window.scrollY")
    click_on "Marca com a feta: Tasca 25"
    assert_no_selector "main section li", text: "Tasca 25"

    assert_operator before, :>, 500
    assert_in_delta before, evaluate_script("window.scrollY"), 200
  end

  test "a piece is added from the page of the manual" do
    protect_from_forgery do
      visit gestio_manual_path(manuals(:winter_dinner))
      find("summary", text: "Afegeix una partida").click
      within "#budget_lines form" do
        fill_in "Partida", with: "Flors"
        fill_in "Preu (¥)", with: "500"
        click_on "Afegeix"
      end
      assert_selector "#budget_lines li", text: /Flors: ¥500|Flors: 500 ¥/
    end
  end
end
