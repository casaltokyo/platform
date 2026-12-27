require "test_helper"

class ClientIpTest < ActionDispatch::IntegrationTest
  VISITOR = "198.51.100.7"
  FORGED = "203.0.113.9"
  # The visitor's address as the edge writes it, then the proxy inside the server.
  CHAIN = "#{VISITOR}, 172.18.0.2"

  test "a forged X-Forwarded-For does not change the visitor's address" do
    assert_visitor "X-Forwarded-For" => "#{FORGED}, 127.0.0.1, #{CHAIN}"
  end

  test "a forged Forwarded header does not change it" do
    assert_visitor "X-Forwarded-For" => CHAIN, "Forwarded" => "for=#{FORGED}"
  end

  test "a forged Client-IP header does not change it, nor end in an error" do
    assert_visitor "X-Forwarded-For" => CHAIN, "Client-IP" => FORGED
  end

  private

  def assert_visitor(headers)
    get "/up", headers:, env: {"REMOTE_ADDR" => "127.0.0.1"}

    assert_response :success
    assert_equal [VISITOR, VISITOR], [request.remote_ip, request.ip]
  end
end
