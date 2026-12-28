require "application_system_test_case"
require "support/sample_grant_year"

class AccountsSystemTest < ApplicationSystemTestCase
  include SampleGrantYear

  setup do
    fill_in_year
    sign_in members(:anna)
    page.driver.browser.execute_cdp("Browser.grantPermissions", permissions: %w[clipboardReadWrite clipboardSanitizedWrite])
  end

  test "the rows are copied with their tabs and their lines, as the sheet needs them" do
    visit gestio_grant_report_path
    click_on "Mira les 3 despeses i les files per enganxar"
    within("#columns-P-Z") do
      click_on "Copia: Columnes P-Z"
      assert_text "Copiat"
    end

    assert_equal report.line("L2").rows.blocks["P-Z"], evaluate_async_script("navigator.clipboard.readText().then(arguments[0])").delete("\r")
  end

  test "a member types the amounts of the year with cents and sees how far the line is" do
    visit gestio_grant_report_path
    fill_in "L4: atorgat (€)", with: "20.55"
    fill_in "L4: per justificar (€)", with: "62.31"
    click_on "Desa els imports"

    assert_text "S'han desat els imports."
    within("#L4") { assert_text "49,9% justificat" }
  end
end
