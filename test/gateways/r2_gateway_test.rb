require "test_helper"

class R2GatewayTest < ActiveSupport::TestCase
  KEYS = {r2_access_key_id: "id", r2_account_id: "account", r2_bucket: "bucket", r2_secret_access_key: "secret"}
  ADDRESS = "https://account.r2.cloudflarestorage.com/bucket/abc.webp"

  test "a file is stored and signed" do
    file = file_fixture("picture.png")
    request = stub_request(:put, ADDRESS).with(body: file.binread, headers: {
      "Content-Length" => file.size.to_s, "Content-Md5" => "sum", "Content-Type" => "application/octet-stream",
      "X-Amz-Content-Sha256" => "UNSIGNED-PAYLOAD",
      "Authorization" => %r{\AAWS4-HMAC-SHA256 Credential=id/\d{8}/auto/s3/aws4_request, SignedHeaders=content-md5;content-type;host;x-amz-content-sha256;x-amz-date, Signature=\h{64}\z}
    })

    r2 { |gateway| file.open("rb") { gateway.store "abc.webp", it, checksum: "sum" } }

    assert_requested request
  end

  test "a file is deleted" do
    request = stub_request(:delete, ADDRESS).with(headers: {"Authorization" => /SignedHeaders=host;x-amz-content-sha256;x-amz-date/}).to_return(status: 204)

    r2 { it.delete "abc.webp" }

    assert_requested request
  end

  test "a file is fetched, signed" do
    stub_request(:get, ADDRESS).with(headers: {"Authorization" => /SignedHeaders=host;x-amz-content-sha256;x-amz-date/}).to_return(body: "picture")
    file = StringIO.new

    r2 { it.fetch "abc.webp", file }

    assert_equal "picture", file.string
  end

  test "a file that is cut on the way is asked for again, not taken for a damaged one" do
    server = TCPServer.new("127.0.0.1", 0)
    answering = Thread.new { server.accept.tap { it.readpartial(4096) && it.write("HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\ncut") }.close }
    WebMock.allow_net_connect!
    request = Net::HTTP::Get.new(URI("http://127.0.0.1:#{server.addr[1]}/"))

    assert_raises(ApplicationGateway::Unavailable) do
      r2 do |gateway|
        gateway.define_singleton_method(:signed) { |_| request }
        gateway.fetch "abc.webp", StringIO.new
      end
    end
  ensure
    WebMock.disable_net_connect!
    answering.kill
    server.close
  end

  test "a file that is not there is told apart from a wrong name of the bucket, and its answer is not written" do
    {"NoSuchKey" => R2Gateway::NotThere, "NoSuchBucket" => ApplicationGateway::Refused}.each do |code, error|
      stub_request(:get, ADDRESS).to_return status: 404, body: "<Error><Code>#{code}</Code></Error>"
      file = StringIO.new

      assert_instance_of error, assert_raises(ApplicationGateway::Refused) { r2 { it.fetch "abc.webp", file } }
      assert_empty file.string
    end
  end

  test "a wrong key is refused with the reason of R2" do
    stub_request(:delete, ADDRESS).to_return status: 403, body: "<Error><Code>AccessDenied</Code><Message>Access Denied</Message></Error>"
    assert_equal "account.r2.cloudflarestorage.com: 403 AccessDenied", assert_raises(ApplicationGateway::Refused) { r2 { it.delete "abc.webp" } }.message
  end

  private

  def r2(&) = on_the_server(**KEYS) { yield R2Gateway.current(part: nil) }
end
