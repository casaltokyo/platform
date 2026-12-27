require "application_system_test_case"

class HomeTest < ApplicationSystemTestCase
  test "the home page opens with its styles and its JavaScript" do
    visit root_path

    assert_selector "h1", text: /la comunitat catalana\s+a tòquio/i
    assert_equal "700", find("h1").style("font-weight")["font-weight"]
    assert evaluate_async_script("import('@hotwired/turbo-rails').then(({ Turbo }) => arguments[0](Turbo.session.started))")
  end
end
