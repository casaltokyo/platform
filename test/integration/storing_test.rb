require "test_helper"

class StoringTest < ActionDispatch::IntegrationTest
  test "a page is not stored unless it says so" do
    get root_path

    assert_response :success
    assert_equal "no-store", response.headers["cache-control"]
  end

  test "a public page opens no session" do
    protection = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    get root_path

    assert_response :success
    assert_empty response.cookies
  ensure
    ActionController::Base.allow_forgery_protection = protection
  end
end
