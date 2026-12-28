require "application_system_test_case"
require "support/journey"
require "support/photo_refusals"

# From last year's activity to what is told of this year's.
class ActivityJourneyTest < ApplicationSystemTestCase
  include Journey
  include PhotoRefusals

  setup { everybody_allows_photos }

  test "an activity goes from an idea to its recap, and one record gives the page, the calendar, the tasks and the texts" do
    as members(:anna)
    duplicate_last_year
    save_the_date
    publish_the_details_in_both_languages
    the_clock_closes_it
    tell_how_it_went
  end

  private

  def duplicate_last_year
    page.current_window.resize_to 1400, 900
    visit gestio_activity_text_path(activities(:walk), "ca")
    fill_in_moment "duplicate-starts-at", Time.zone.local(2027, 2, 14, 10)
    click_on "Duplica"
    assert_selector "#phase h2", text: "Provisional"
    @activity = Activity.order(:created_at).last
    within_language("Català") { fill_in "Títol", with: "Passejada pel riu" }
    assert_text "Esborrany desat"
    assert_equal [Time.zone.local(2027, 2, 14, 10), "tentative"], [@activity.starts_at, @activity.phase]
  end

  def save_the_date
    click_on "Anuncia la data"
    assert_text "S'ha anunciat la data"
    visit "/activitats"
    click_on "Passejada pel riu", match: :first
    assert_text "Reserva't el dia!"
    let_the_platform_work
    %w[public board].each { |calendar| assert_equal 1, Fake::GoogleCalendarGateway.shown(calendar).count { it["summary"].include? "Passejada pel riu" }, calendar }
  end

  def publish_the_details_in_both_languages
    visit gestio_activity_text_path(@activity, "ca")
    within "#settings" do
      fill_in "Adult", with: "0"
      moment "sign_up_opens_at", 1.day.ago
      moment "sign_up_closes_at", Time.zone.local(2027, 2, 12, 23, 59)
      check "Efectiu", allow_label_click: true if has_field?("Efectiu", wait: 0)
      click_on "Desa", exact: true
      assert_selector "[role=status]", text: "Desat."
    end
    click_on "Publica els detalls"
    assert_text "S'han publicat els detalls"

    accept_confirm { find("#ask-translation-ja").click }
    assert_text "L'assistent està fent la traducció"
    let_the_platform_work
    within_language("Japonès") do
      click_on "Obre-la"
      assert_field "Títol", with: "[Japanese] Passejada pel riu"
      click_on "Publica"
    end
    assert_text "Publicat."
    visit "/ja#{@activity.reload.path}"
    assert_selector "h1", text: "[Japanese] Passejada pel riu"
    scroll_to find("#sign_up")
    assert_selector "turbo-frame#places input[type=submit]"
  end

  def the_clock_closes_it
    travel_to Time.zone.local(2027, 2, 13, 9)
    visit @activity.path
    assert_text "La inscripció està tancada."
    assert_no_selector "turbo-frame#places input[type=submit]"
  end

  def tell_how_it_went
    travel_to Time.zone.local(2027, 2, 15, 9)
    as members(:anna)
    perform_enqueued_jobs { RecapRequestsJob.perform_later }
    visit gestio_tasks_path
    assert_text "Explica com ha anat: Passejada pel riu"

    visit gestio_activity_recap_path(@activity)
    {"Adults" => 12, "6 a 17 anys" => 3, "0 a 5 anys" => 0}.each { |group, number| fill_in group, with: number }
    fill_in "Resum", with: "Vam caminar pel riu i vam dinar plegats. " * 12
    fill_in "Què cal canviar la propera vegada", with: "Portar més aigua"
    click_on "Desa"
    assert_text "S'ha desat. Gràcies!"

    visit gestio_activity_gallery_path(@activity)
    click_on "Comença la galeria"
    attach_file "Puja fotos", [draw(1200, 800)], make_visible: true
    click_on "Puja-les"
    assert_selector "#photos input[type=checkbox]:checked", count: 1
    perform_enqueued_jobs
    click_on "Desa i publica les triades"
    assert_text "Les fotos ja són a la web"
    perform_enqueued_jobs

    visit gestio_activity_text_path(@activity, "ca")
    click_on "Publica el resum"
    assert_text "S'ha publicat el resum"
    visit @activity.path
    assert_text "Aquesta activitat ja s'ha acabat."
    visit "#{@activity.path}/fotos"
    assert_selector "main li img", count: 1
    assert_equal ["recap", 12], [@activity.reload.phase, @activity.recap.adults]
  end

  def fill_in_moment(id, time) = execute_script("document.getElementById(arguments[0]).value = arguments[1]", id, time.strftime("%Y-%m-%dT%H:%M"))
end
