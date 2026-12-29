require "application_system_test_case"
require "support/held_uploads"
require "support/sent_photos"

class PhotoUploadSystemTest < ApplicationSystemTestCase
  include HeldUploads
  include SentPhotos

  teardown { page.current_window.resize_to 1280, 900 }

  test "somebody sends the photos of a phone one by one, and reads which one was refused" do
    page.current_window.resize_to 390, 844
    say_who_sends
    attach_file "Fotos", [draw(600, 400), with_ending(".jpg", "%PDF-1.4"), draw(400, 600)], make_visible: true
    click_on "Envia-les"
    assert_text "Han arribat 2 fotos"
    assert_selector "#photos_refused li", count: 1
    # Only the script of the page empties the field.
    assert_field "Fotos", with: ""
    assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, 390
    assert_equal 2, Photo.held.count
  end

  test "when a text has changed, the rest is not sent, and the page asks again" do
    say_who_sends
    publish_another "privacy"
    attach_file "Fotos", [draw(300, 400), draw(300, 200), draw(200, 200)], make_visible: true
    requests = requests_with_a_photo do
      click_on "Envia-les"
      assert_unchecked_field "consent"
    end
    assert_equal 1, requests
    assert_no_selector "main [role=alert] li"
    assert_empty Photo.held
  end

  test "whoever has left the page by then reads on the next one which photos were not sent" do
    say_who_sends
    hold_uploads after: 0
    attach_file "Fotos", [draw(300, 400), draw(300, 200)], make_visible: true
    requests = requests_with_a_photo do
      click_on "Envia-les"
      within("footer") { click_on "Qui som" }
      assert_selector "h1", text: /qui som/i
      publish_another "privacy"
      let_all_through
      assert_selector "main > [role=alert] li", text: "no ha arribat", count: 2
    end
    assert_equal 1, requests
  end

  private

  def say_who_sends
    @walk = activities(:walk)
    visit photo_sender_path(secret: @walk.open_photo_link(by: members(:anna)).secret)
    fill_in "El teu nom", with: "Pau Inventat"
    check "consent"
    click_on "Continua"
    assert_field "Fotos"
  end

  def requests_with_a_photo(&)
    requests = Concurrent::AtomicFixnum.new
    count = ->(event) { requests.increment if event.payload.values_at(:controller, :action) == %w[Open::PhotoUploadsController create] }
    ActiveSupport::Notifications.subscribed(count, "start_processing.action_controller", &)
    requests.value
  end
end
