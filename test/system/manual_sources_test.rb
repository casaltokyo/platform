require "application_system_test_case"

class ManualSourcesSystemTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  test "the page that waits for the file shows its tabs by itself" do
    sign_in members(:anna)
    visit gestio_manual_path(manuals(:winter_dinner))
    fill_in "Enllaç del full de càlcul o del document", with: "https://docs.google.com/spreadsheets/d/1AbCdEfGhIjKl/edit"
    click_on "Mira'n les pestanyes"
    assert_text "S'està llegint el fitxer."

    perform_enqueued_jobs
    assert_field "Inscripcions", checked: false, wait: 10
    assert_no_text "S'està llegint el fitxer."
  end
end
