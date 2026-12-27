require "test_helper"

class PrivateFilesTest < ActionDispatch::IntegrationTest
  test "no address of Active Storage serves a file" do
    assert_not_empty Rails.application.routes.routes
    assert_empty Rails.application.routes.routes.map { it.path.spec.to_s }.grep(/active_storage/)
  end
end
