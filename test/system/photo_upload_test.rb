require "application_system_test_case"
require "support/sent_photos"

class PhotoUploadSystemTest < ApplicationSystemTestCase
  include SentPhotos

  teardown { page.current_window.resize_to 1280, 900 }

  test "somebody sends the photos of a phone one by one, and reads which one was refused" do
    @walk = activities(:walk)
    page.current_window.resize_to 390, 844
    visit photo_sender_path(secret: @walk.open_photo_link(by: members(:anna)).secret)
    fill_in "El teu nom", with: "Pau Inventat"
    check "consent"
    click_on "Continua"
    attach_file "Fotos", [draw(600, 400), with_ending(".jpg", "%PDF-1.4"), draw(400, 600)], make_visible: true
    click_on "Envia-les"
    assert_text "Han arribat 2 fotos"
    assert_selector "#photos_refused li", count: 1
    # Only the script of the page empties the field.
    assert_field "Fotos", with: ""
    assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, 390
    assert_equal 2, Photo.held.count

    publish_another "privacy"
    attach_file "Fotos", [draw(300, 400), draw(300, 200)], make_visible: true
    click_on "Envia-les"
    assert_unchecked_field "consent"
    assert_no_selector "main [role=alert] li"
    assert_equal 2, Photo.held.count
  end
end
