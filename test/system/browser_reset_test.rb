require "application_system_test_case"

class BrowserResetTest < ApplicationSystemTestCase
  test "nothing a test leaves in the browser reaches the next one" do
    visit root_path
    execute_script "localStorage.setItem('left', 'here'); document.cookie = 'left=here'"
    assert_equal "here", evaluate_script("localStorage.getItem('left')")

    Capybara.reset_sessions!
    visit root_path

    assert_nil evaluate_script("localStorage.getItem('left')")
    assert_not_includes evaluate_script("document.cookie"), "left"
  end
end
