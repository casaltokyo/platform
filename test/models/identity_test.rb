require "test_helper"

class IdentityTest < ActiveSupport::TestCase
  test "an address has one identity, however it is written" do
    identity = Identity.for("dolors@example.com")

    [" Dolors@Example.com ", "ｄｏｌｏｒｓ@example.com"].each { assert_equal identity, Identity.for(it) }
  end
end
