require "application_system_test_case"
require "support/forgery_protection"

class ActivitySystemTest < ApplicationSystemTestCase
  include ForgeryProtection

  setup do
    Capybara.default_max_wait_time = 6
    sign_in members(:anna)
    page.current_window.resize_to 1000, 900
  end

  teardown do
    Capybara.default_max_wait_time = 2
    page.current_window.resize_to 1280, 900
  end

  test "an activity goes from tentative to recap with one click for each phase" do
    protect_from_forgery do
      visit gestio_activities_path
      fill_in "Títol d'una activitat nova", with: "Taller de panellets"
      moment "record_starts_at", 1.month.from_now.change(hour: 15)
      moment "record_ends_at", 1.month.from_now.change(hour: 17)
      select "Pública i gratuïta", from: "Tipus"
      click_on "Crea l'activitat"
      assert_selector "#phase h2", text: "Provisional"
      activity = Activity.last

      write "Amb ametlla i pinyons."
      click_on "Anuncia la data"
      assert_text "S'ha anunciat la data"
      visit activity.path
      assert_text "Reserva't el dia!"
      # What was on the screen went out with the click, without waiting for the save.
      assert_text "Amb ametlla i pinyons."

      visit gestio_activity_text_path(activity, "ca")
      click_on "Publica els detalls"
      assert_text "S'han publicat els detalls"
      visit activity.path
      assert_selector "#inscripcio", text: "La data d'inscripció encara no està decidida."

      # The clock of the server moves, and that of the browser does not matter.
      activity.reload.update! starts_at: 3.hours.ago, ends_at: 1.hour.ago
      visit gestio_activity_text_path(activity, "ca")
      assert_selector "#phase h2", text: "Acabada"
      write " Van sortir rodons."
      click_on "Publica el resum"
      assert_text "S'ha publicat el resum"
      visit activity.path
      assert_text "Aquesta activitat ja s'ha acabat."
      assert_text "Van sortir rodons."
      assert_equal "recap", activity.reload.phase
    end
  end

  test "a phase asks before it publishes without what could not be saved" do
    activity = activities(:dinner)
    visit gestio_activity_text_path(activity, "ca")
    activity.save_draft("ca", seen: activity.newest_edition("ca").mark, by: members(:bernat), title: "Del Bernat", blocks: [])
    fill_in "title-ca", with: "De l'Anna"
    assert_text "Bernat Prova ha canviat o publicat aquest text"

    dismiss_confirm { click_on "Publica els detalls" }
    assert_field "title-ca", with: "De l'Anna"
    assert_equal "save_the_date", activity.reload.phase

    accept_confirm { click_on "Publica els detalls" }
    assert_text "algú ha canviat el text mentrestant"
    assert_field "title-ca", with: "Del Bernat"
    assert_equal "save_the_date", activity.reload.phase

    click_on "Publica els detalls"
    assert_text "S'han publicat els detalls"
    assert_equal ["details", "Del Bernat"], [activity.reload.phase, activity.live_edition("ca").title]
  end

  test "a phase asks before it publishes without the settings that were not saved" do
    activity = activities(:dinner)
    visit gestio_activity_text_path(activity, "ca")
    fill_in "title-ca", with: "Sopar amb postres"
    within("#settings") { find("[name='record[places]']").set "45" }
    dismiss_confirm("Hi ha canvis a sota del text") { click_on "Publica els detalls" }
    assert_no_selector "#phase form[inert]"
    assert_equal "save_the_date", activity.reload.phase

    within "#settings" do
      fill_in "Adreça", exact: true, with: activities(:chestnuts).path.delete_prefix("/activitats/")
      click_on "Desa", exact: true
      assert_selector "#path-errors [role=alert]"
    end
    dismiss_confirm("Hi ha canvis a sota del text") { click_on "Publica els detalls" }

    within "#settings" do
      fill_in "Adreça", exact: true, with: "sopar"
      click_on "Desa", exact: true
      assert_selector "[role=status]", text: "Desat."
    end
    find("[name='record[places]']").set "50"
    fill_in "title-ca", with: "Sopar de Nadal"
    accept_confirm("Hi ha canvis a sota del text") { click_on "Publica els detalls" }
    assert_text "S'han publicat els detalls"
    assert_equal ["details", 45, "Sopar de Nadal"], [activity.reload.phase, activity.places, activity.live_edition("ca").title]
  end

  test "settings that somebody else saved meanwhile are shown above the button, and a second click saves on purpose" do
    activity = activities(:dinner)
    visit gestio_activity_text_path(activity, "ca")
    places = find("[name='record[places]']")
    places.set "45"
    assert activity.save_settings({places: 30}, read: activity.settings_read, by: members(:bernat))

    within "#settings" do
      click_on "Desa", exact: true
      assert_selector "[role=alert]", text: "Bernat Prova ho ha canviat"
      assert_selector "[role=alert] dl", exact_text: "Places: 30"
      assert_selector "[role=alert]:focus"
      assert_field "record[places]", with: "45"
    end
    assert_equal 30, activity.reload.places
    dismiss_confirm("Hi ha canvis a sota del text") { click_on "Publica els detalls" }

    within "#settings" do
      click_on "Desa", exact: true
      assert_selector "[role=status]", text: "Desat."
      assert_no_selector "[role=alert]"
      find("[name='record[places]']").set "50"
      form = find("[name=settings_read]", visible: false).value
      click_on "Desa", exact: true
      assert_no_selector "[name=settings_read][value='#{form}']", visible: false
      assert_no_selector "[role=alert]"
    end
    click_on "Publica els detalls"
    assert_text "S'han publicat els detalls"
    assert_equal ["details", 50], [activity.reload.phase, activity.places]
  end

  test "a form of a page of its own shows too why it was not saved" do
    venue = venues(:hall)
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 600, deviceScaleFactor: 1, mobile: true)
    visit edit_gestio_venue_path(venue)
    fill_in "Nom en català", with: "Sala"
    assert venue.save_settings({name_ca: "Sala gran"}, read: venue.settings_read, by: members(:bernat))
    click_on "Desa"

    assert_selector "[role=alert]:focus", text: "Bernat Prova ho ha canviat"
    assert find("[role=alert]").evaluate_script("this.getBoundingClientRect().top < innerHeight - 100")
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  test "the text asks too before it is published without the settings that were not saved" do
    activity = activities(:chestnuts)
    visit gestio_activity_text_path(activity, "ca")
    fill_in "title-ca", with: "Castanyada amb panellets"
    within("#settings") { fill_in "Adult", with: "4500" }
    dismiss_confirm("Hi ha canvis a sota del text") { find("#text-ca").click_on "Publica" }
    assert_selector "#text-ca [data-autosave-target=answer]", text: "Esborrany desat"
    assert_field "Adult", with: "4500"
    assert_equal "Castanyada", activity.reload.live_edition("ca").title

    accept_confirm("Hi ha canvis a sota del text") { find("#text-ca").click_on "Publica" }
    assert_field "Adult", with: "3000"
    assert_equal "Castanyada amb panellets", activity.reload.live_edition("ca").title
  end

  test "a phase that does not arrive leaves its button to be pressed again" do
    activity = activities(:dinner)
    visit gestio_activity_text_path(activity, "ca")
    activity.save_draft("ca", seen: activity.newest_edition("ca").mark, by: members(:bernat), title: "Del Bernat", blocks: [])
    fill_in "title-ca", with: "De l'Anna"
    assert_text "Bernat Prova ha canviat o publicat aquest text"

    page.driver.browser.network_conditions = {offline: true, latency: 0, throughput: -1}
    accept_confirm { click_on "Publica els detalls" }
    assert_no_selector "#phase form[inert]"
    page.driver.browser.delete_network_conditions
    accept_confirm { click_on "Publica els detalls" }
    assert_text "algú ha canviat el text mentrestant"
  ensure
    page.driver.browser.delete_network_conditions
  end

  test "a phase asks once when one text could not be saved and the other is still to be" do
    page.current_window.resize_to 1400, 900
    activity = activities(:dinner)
    activity.save_draft("ja", seen: activity.newest_edition("ja")&.mark, by: members(:anna), title: "夕食会", blocks: [])
    visit gestio_activity_text_path(activity, "ca")
    activity.save_draft("ca", seen: activity.reload.newest_edition("ca").mark, by: members(:bernat), title: "Del Bernat", blocks: [])
    fill_in "title-ca", with: "De l'Anna"
    assert_text "Bernat Prova ha canviat o publicat aquest text"
    execute_script "document.getElementById('text-ja').dataset.autosaveDelayValue = 60000"
    fill_in "title-ja", with: "忘年会"

    page.driver.browser.network_conditions = {offline: true, latency: 0, throughput: -1}
    accept_confirm { click_on "Publica els detalls" }
    assert_text "No s'ha pogut desar"
    assert_no_selector "#phase form[inert]"
    page.driver.browser.delete_network_conditions
    fill_in "title-ja", with: "忘年会2126"
    assert_selector "#text-ja [data-autosave-target=answer]", text: "Esborrany desat"

    fill_in "title-ja", with: "忘年会"
    accept_confirm { click_on "Publica els detalls" }
    assert_text "algú ha canviat el text mentrestant"
    assert_equal "忘年会", activity.reload.newest_edition("ja").title
  ensure
    page.driver.browser.delete_network_conditions
  end

  test "a phase asks once when neither of the two texts could be saved" do
    page.current_window.resize_to 1400, 900
    activity = activities(:dinner)
    activity.save_draft("ja", seen: activity.newest_edition("ja")&.mark, by: members(:anna), title: "夕食会", blocks: [])
    visit gestio_activity_text_path(activity, "ca")
    %w[ca ja].each { |language| activity.save_draft(language, seen: activity.reload.newest_edition(language).mark, by: members(:bernat), title: "Del Bernat", blocks: []) }
    %w[ca ja].each { fill_in "title-#{it}", with: "De l'Anna" }
    assert_text "Bernat Prova ha canviat o publicat aquest text", count: 2

    accept_confirm { click_on "Publica els detalls" }
    assert_text "algú ha canviat el text mentrestant"
    assert_field "title-ca", with: "Del Bernat"
  end

  test "the settings of an activity are saved next to its text, with a product and without a price" do
    activity = activities(:chestnuts)
    visit gestio_activity_text_path(activity, "ca")
    within "#settings" do
      fill_in "Menor (6-17)", with: ""
      all("input[name$='[name_ca]']").last.set "Tassa"
      all("input[name$='[name_ja]']").last.set "カップ"
      all("div:has(> input[name$='[name_ca]']) ~ div input[name$='[price]']").last.set "800"
      click_on "Desa", exact: true
      assert_selector "[role=status]", text: "Desat."
      assert_selector "input[value='Tassa']"
    end

    assert_equal ["Adult", "Infant", "Davantal", "Tassa"], activity.reload.rates.map { it.name || I18n.t(it.category, scope: "public.activities.rates")[/\w+/] }
  end

  test "an internal activity that becomes public says where its new buttons are, and keeps what was written" do
    meeting = activities(:board_meeting)
    visit gestio_activity_text_path(meeting, "ca")
    fill_in "Títol", with: "Festa major", match: :first
    within "#settings" do
      click_on "Desa"
      assert_text "Desat"
      assert_no_link "Torna a obrir aquesta pàgina per veure'ls"
      select "Pública i gratuïta", from: "Tipus"
      click_on "Desa"
      click_on "Torna a obrir aquesta pàgina per veure'ls"
    end

    assert_button "Anuncia la data"
    assert_field "Títol", with: "Festa major", match: :first
  end

  test "a visitor copies the address of the venue" do
    page.driver.browser.execute_cdp("Browser.grantPermissions", permissions: %w[clipboardReadWrite clipboardSanitizedWrite])
    visit "/ja/activitats/castanyada-2126"
    click_on "住所をコピー"

    assert_text "コピーしました"
    assert_equal venues(:hall).address, evaluate_async_script("navigator.clipboard.readText().then(arguments[0])")
  end

  private

  # The field of a browser takes its parts in the order of its own language.
  def moment(field, time)
    execute_script "document.querySelector('[id$=#{field}]').value = arguments[0]", time.strftime("%Y-%m-%dT%H:%M")
  end

  def write(words)
    find("#text-ca lexxy-editor [contenteditable]").send_keys %i[control end], words
  end
end
