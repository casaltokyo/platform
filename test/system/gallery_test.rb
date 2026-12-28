require "application_system_test_case"
require "support/photo_refusals"
require "support/sample_photos"

class GallerySystemTest < ApplicationSystemTestCase
  include PhotoRefusals
  include SamplePhotos

  setup do
    everybody_allows_photos
    sign_in members(:anna)
  end

  teardown { page.current_window.resize_to 1280, 900 }

  test "a member uploads photos of an activity, looks for who does not want to appear and publishes them" do
    refuse
    page.current_window.resize_to 390, 844
    visit gestio_activity_gallery_path(activities(:dinner))
    click_on "Comença la galeria"
    attach_file "Puja fotos", [draw(1200, 800), draw(800, 1200)], make_visible: true
    click_on "Puja-les"
    assert_selector "#photos input[type=checkbox]:checked", count: 2
    perform_enqueued_jobs
    fill_in "Qui ha fet les fotos", with: "Pau Inventat"
    click_on "Desa i publica les triades"

    within "#photo-check" do
      assert_text "Dolors Prova"
      click_on "No hi surt ningú de la llista: publica-les"
    end
    assert_text "Les fotos ja són a la web"
    perform_enqueued_jobs

    visit "/activitats/sopar-2126/fotos"
    assert_selector "main li img", count: 2
    pictures = evaluate_script("[...document.querySelectorAll('main li img')].map(image => { image.loading = 'eager'; const box = image.getBoundingClientRect(); return [Math.round(box.width), Math.round(box.width / box.height * 100)] })")
    # Two columns from side to side, and nothing is cut.
    assert_equal [67, 150], pictures.map(&:last).sort
    assert_in_delta evaluate_script("document.documentElement.clientWidth"), pictures.sum(&:first) + 6, 1
    assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, 390
  end
end
