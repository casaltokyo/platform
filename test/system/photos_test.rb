require "application_system_test_case"
require "support/photo_picker_page"
require "support/sample_photos"

class PhotosSystemTest < ApplicationSystemTestCase
  include PhotoPickerPage
  include SamplePhotos

  setup { sign_in members(:anna) }

  test "pictures are uploaded one by one, and the refused one says why" do
    visit gestio_album_path(albums(:castanyada))
    perform_enqueued_jobs do
      attach_file "Puja fotos", [named("panellets.jpg"), with_ending(".NEF", "MM\x00*NIKON".b), named("castanyes.jpg")]
      click_on "Puja-les"

      assert_selector "#photos > li", count: 2
      assert_selector "[role=alert] li", text: "és un fitxer RAW de la càmera", count: 1
      assert_field "Puja fotos", disabled: false
    end
    assert_equal 2, albums(:castanyada).photos.count
    # The page asks for the pictures by itself.
    assert_selector "#photos img[alt='castanyes.jpg']", wait: 10
  end

  test "a picture that does not arrive is named" do
    visit gestio_album_path(albums(:castanyada))
    attach_file "Puja fotos", [named("panellets.jpg")]
    page.driver.browser.network_conditions = {offline: true, latency: 0, throughput: 0}
    click_on "Puja-les"

    assert_selector "[role=alert] li", text: "panellets.jpg no ha arribat"
  ensure
    page.driver.browser.delete_network_conditions
  end

  test "the pictures that were not sent yet still arrive when the page is left" do
    visit gestio_album_path(albums(:castanyada))
    slow_down
    attach_file "Puja fotos", Array.new(4) { named("foto-#{it}.jpg") }
    click_on "Puja-les"
    assert_selector "#photos > li", count: 1
    assert closing_warns?
    click_on "Fotos", match: :first
    assert_selector "h1", text: "Fotos", exact_text: true

    page.document.synchronize(10) { Photo.where.not(id: photos.map(&:id)).count == 4 || raise(Capybara::ElementNotFound) }
    page.go_back
    assert_field "Puja fotos", disabled: false
    assert_not closing_warns?
  ensure
    page.driver.browser.delete_network_conditions
  end

  test "what goes wrong after the page is left is said on the next one, and nothing else is added to it" do
    other = Album.create!(name: "Calçotada")
    new_photo album: other
    visit gestio_album_path(albums(:castanyada))
    slow_down
    attach_file "Puja fotos", [named("primera.jpg"), named("segona.jpg"), with_ending(".NEF", "MM\x00*NIKON".b), named("quarta.jpg")]
    click_on "Puja-les"
    assert_selector "#photos > li", count: 1
    click_on "Fotos", match: :first
    click_on "Calçotada"
    assert_selector "h1", text: "Calçotada"

    assert_selector "main > [role=alert] li", text: "és un fitxer RAW de la càmera", count: 1
    page.document.synchronize(10) { Photo.where.not(id: photos.map(&:id)).count == 4 && !closing_warns? || raise(Capybara::ElementNotFound) }
    assert_selector "#photos > li", count: 1
    assert_equal 3, albums(:castanyada).photos.count
  ensure
    page.driver.browser.delete_network_conditions
  end

  test "a refusal is not said again on the next page, and a picture that does not arrive after leaving is named" do
    visit gestio_album_path(albums(:castanyada))
    slow_down
    attach_file "Puja fotos", [with_ending(".NEF", "MM\x00*NIKON".b), *Array.new(8) { named("foto-#{it}.jpg") }]
    click_on "Puja-les"
    assert_selector "[role=alert] li", text: "és un fitxer RAW de la càmera"
    click_on "Fotos", match: :first
    assert_selector "h1", text: "Fotos", exact_text: true
    Session.destroy_all

    assert_selector "main > [role=alert] li", text: "no ha arribat", minimum: 1
    assert_no_text "és un fitxer RAW de la càmera"
    page.document.synchronize(10) { !closing_warns? || raise(Capybara::ElementNotFound) }
    assert_text "foto-7.jpg no ha arribat", count: 1
  ensure
    page.driver.browser.delete_network_conditions
  end

  test "a form is not saved while its photos are on their way" do
    visit "/gestio/peces"
    within_picker "Fotos" do
      open_album
      slow_down
      attach_file "Puja fotos", Array.new(3) { named("foto-#{it}.jpg") }
      click_on "Puja-les"
      assert_text "S'està pujant la foto"
      assert_no_link "Tots els àlbums"
      click_on "Fet"
      assert_no_selector "dialog"
    end
    click_on "Desa la peça"

    within_picker "Fotos" do
      assert_text "Fotos triades: 3"
      assert_field "Puja fotos", disabled: false
      assert_link "Tots els àlbums"
      click_on "Fet"
    end
    click_on "Desa la peça"
    assert_selector "#sent"
    assert_selector "ol > li", count: 3
  ensure
    page.driver.browser.delete_network_conditions
  end

  test "photos that are never ready do not hold up the others" do
    path = draw(20, 20)
    first = new_photo path, description_ca: "D'hora"
    Array.new(49) { new_photo path }
    clear_enqueued_jobs
    late = new_photo path, description_ca: "Tard"
    visit gestio_album_path(albums(:castanyada))
    assert_selector "[data-photo-progress-target=waiting]", count: 51
    make_ready late
    assert_selector "img[alt=Tard]", wait: 12
    make_ready first
    assert_selector "img[alt=\"D'hora\"]", wait: 12
  end

  test "a picture sent after the session ended is named" do
    visit gestio_album_path(albums(:castanyada))
    attach_file "Puja fotos", [named("panellets.jpg")]
    Session.destroy_all
    click_on "Puja-les"

    assert_selector "[role=alert] li", text: "panellets.jpg no ha arribat"
  end

  test "an album made in another tab appears in the picker" do
    Album.destroy_all
    visit "/gestio/peces"
    within_picker "Fotos" do
      click_on "Tria fotos"
      assert_text "Encara no hi ha cap àlbum"
      Album.create! name: "Calçotada"
      execute_script "document.dispatchEvent(new Event('visibilitychange'))"
      assert_link "Calçotada"
      click_on "Fet"

      Album.create! name: "Sant Jordi"
      click_on "Tria fotos"
      assert_link "Sant Jordi"
    end
  end

  test "photos are chosen from the albums, put in order, taken away and sent" do
    %w[Primera Segona Tercera].each { ready_photo description_ca: it }
    visit "/gestio/peces"
    fill_in "Títol", with: "Castanyada"

    within_picker "Fotos" do
      open_album
      check "Tercera"
      check "Primera"
      check "Segona"
      assert_text "Fotos triades: 3"
      uncheck "Tercera"
      assert_text "Fotos triades: 2"
      check "Tercera"
      click_on "Fet"
      assert_no_selector "dialog"
      assert_equal %w[Primera Segona Tercera], chosen

      find_button("Mou abans: Tercera", enable_aria_label: true).click
      assert_equal %w[Primera Tercera Segona], chosen
      assert_equal "Mou abans: Tercera", focused
      find_button("Mou després: Primera", enable_aria_label: true).click
      assert_equal %w[Tercera Primera Segona], chosen
      find_button("Treu: Segona", enable_aria_label: true).click
      assert_equal %w[Tercera Primera], chosen
      assert_equal "Treu: Primera", focused
    end
    click_on "Desa la peça"

    assert_equal({"title" => "Castanyada", "photos" => %w[Tercera Primera], "cover" => []}, sent)
    # The form that comes back has them, and the picker marks them.
    within_picker "Fotos" do
      assert_equal %w[Tercera Primera], chosen
      open_album
      assert_checked_field "Tercera"
      assert_unchecked_field "Segona"
    end
  end

  test "the keyboard is enough, and Enter in the window does not send the form" do
    ready_photo description_ca: "Primera"
    visit "/gestio/peces"
    within_picker("Fotos") { find_button("Tria fotos").send_keys :enter }
    find_link("Castanyada de prova").send_keys :enter
    find_field("Primera").send_keys :space
    find_field("Primera").send_keys :enter
    assert_checked_field "Primera"
    assert_no_selector "#sent"
    find("body").send_keys :escape

    assert_no_selector "dialog"
    assert_equal "Tria fotos", evaluate_script("document.activeElement.textContent")
    within_picker("Fotos") { assert_equal %w[Primera], chosen }
  end

  test "a photo uploaded from the picker is chosen, without losing what the form had" do
    visit "/gestio/peces"
    fill_in "Títol", with: "Castanyada"
    within_picker "Fotos" do
      open_album
      attach_file "Puja fotos", [named("panellets.jpg"), named("castanyes.jpg")]
      click_on "Puja-les"
      assert_checked_field "castanyes.jpg"
      assert_checked_field "panellets.jpg"
      click_on "Fet"
      assert_equal ["Treu: panellets.jpg", "Treu: castanyes.jpg"], all("ol button[aria-label^=Treu]").pluck("aria-label")
    end
    assert_field "Títol", with: "Castanyada"
    click_on "Desa la peça"

    assert_selector "#sent"
    assert_selector "ol > li", count: 2
  end

  test "a field for one photo keeps the last one" do
    %w[Primera Segona].each { ready_photo description_ca: it }
    visit "/gestio/peces"
    within_picker "Portada" do
      click_on "Tria una foto"
      click_on "Castanyada de prova"
      check "Primera"
      check "Segona"
      assert_unchecked_field "Primera"
      click_on "Fet"
      assert_equal %w[Segona], chosen
    end
    click_on "Desa la peça"

    assert_equal %w[Segona], sent["cover"]
  end

  test "the picker fits a phone" do
    ready_photo description_ca: "Primera"
    page.current_window.resize_to 500, 800
    page.driver.browser.execute_cdp "Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true
    visit "/gestio/peces"
    within_picker "Fotos" do
      open_album
      check "Primera"
      assert_equal [390, 844], evaluate_script("(box => [box.width, box.height])(document.querySelector('dialog[open]').getBoundingClientRect())")
      click_on "Fet"
      assert_equal %w[Primera], chosen
    end
    assert_equal 390, evaluate_script("document.documentElement.scrollWidth")
  ensure
    page.driver.browser.execute_cdp "Emulation.clearDeviceMetricsOverride"
    page.current_window.resize_to 1280, 900
  end

  private

  def within_picker(label, &) = within("[role=group][aria-labelledby='#{find("p", text: label, exact_text: true)[:id]}']", &)

  def open_album
    click_on "Tria fotos"
    click_on "Castanyada de prova"
  end

  def slow_down = page.driver.browser.network_conditions = {offline: false, latency: 400, throughput: 10_000_000}

  def make_ready(photo)
    photo.carry_out
    PublicFile.where(key: keys_of(photo)).find_each(&:carry_out)
  end

  def closing_warns? = evaluate_script("(event => { window.dispatchEvent(event); return event.defaultPrevented })(new Event('beforeunload', { cancelable: true }))")
  def chosen = all("ol > li img", minimum: 1).pluck(:alt)
  def focused = evaluate_script("document.activeElement.getAttribute('aria-label')")
  def sent = JSON.parse(find("#sent").text)
  def named(name) = File.join(Dir.mktmpdir(nil, File.dirname(draw(60, 40))), name).tap { FileUtils.cp draw(60, 40), it }
end
