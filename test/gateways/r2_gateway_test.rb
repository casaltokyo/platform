require "test_helper"

class R2GatewayTest < ActiveSupport::TestCase
  KEYS = {r2_access_key_id: "id", r2_account_id: "account", r2_bucket: "bucket", r2_secret_access_key: "secret"}
  ADDRESS = "https://account.r2.cloudflarestorage.com/bucket/abc.webp"

  test "a file is stored with the headers that visitors get, and signed" do
    file = file_fixture("picture.png")
    request = stub_request(:put, ADDRESS).with(body: file.binread, headers: {
      "Cache-Control" => "public, max-age=86400", "Content-Length" => file.size.to_s, "Content-Md5" => "sum", "Content-Type" => "image/webp",
      "X-Amz-Content-Sha256" => "UNSIGNED-PAYLOAD",
      "Authorization" => %r{\AAWS4-HMAC-SHA256 Credential=id/\d{8}/auto/s3/aws4_request, SignedHeaders=content-md5;content-type;host;x-amz-content-sha256;x-amz-date, Signature=\h{64}\z}
    })

    r2 { |gateway| file.open("rb") { gateway.store "abc.webp", it, checksum: "sum", headers: {"Cache-Control" => "public, max-age=86400", "Content-Type" => "image/webp"} } }

    assert_requested request
  end

  test "a file is deleted" do
    request = stub_request(:delete, ADDRESS).with(headers: {"Authorization" => /SignedHeaders=host;x-amz-content-sha256;x-amz-date/}).to_return(status: 204)

    r2 { it.delete "abc.webp" }

    assert_requested request
  end

  test "a wrong key is refused with the reason of R2, and a pause of R2 may pass" do
    stub_request(:delete, ADDRESS).to_return status: 403, body: "<Error><Code>AccessDenied</Code><Message>Access Denied</Message></Error>"
    assert_equal "account.r2.cloudflarestorage.com: 403 AccessDenied", assert_raises(ApplicationGateway::Refused) { r2 { it.delete "abc.webp" } }.message

    stub_request(:delete, ADDRESS).to_return status: 503
    assert_raises(ApplicationGateway::Unavailable) { r2 { it.delete "abc.webp" } }
  end

  private

  def r2(&) = on_the_server(**KEYS) { yield R2Gateway.current(part: nil) }
end
