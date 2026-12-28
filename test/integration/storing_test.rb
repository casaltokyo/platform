require "test_helper"

class StoringTest < ActionDispatch::IntegrationTest
  test "a page is not stored unless it says so" do
    %w[/entra /up].each do |path|
      get path

      assert_response :success
      assert_equal "no-store", response.headers["cache-control"], path
    end
  end

  test "an answer that never reached a controller is not stored" do
    get "/nowhere"

    assert_response :not_found
    assert_equal "no-store", response.headers["cache-control"]
  end

  test "only a complete answer that says public, without a cookie, keeps its header" do
    public_header = {"cache-control" => "public, max-age=60"}

    assert_equal "public, max-age=60", header_after(200, public_header)
    assert_nil header_after(304, {})
    [[304, {"cache-control" => "private"}], [200, {}], [200, {"cache-control" => "max-age=60, private"}], [200, {**public_header, "set-cookie" => "a=1"}], [301, public_header], [500, public_header]].each do |status, headers|
      assert_equal "no-store", header_after(status, headers), [status, headers].inspect
    end
  end

  test "a file asked for by an address that Cloudflare reads as another page is not stored" do
    %w[/404.html%2Fx/.. /404.html%2fx/.. /x/../404.html /x/%2E%2e/404.html /blog/. //404.html /blog//404.html /x\\..\\404.html /x%5C..%5c404.html /%6Aa /j%61].each do |path|
      assert_equal "no-store", header_after(200, {"cache-control" => "public, max-age=60"}, path:), path
    end
  end

  test "an address with one reading keeps its header" do
    %w[/ /blog/ /blog/sant-jordi-2.0 /blog/...i-mes /ja/%E3%83%96 /blog/%C3%A0pats /.well-known/security.txt].each do |path|
      assert_equal "public, max-age=60", header_after(200, {"cache-control" => "public, max-age=60"}, path:), path
    end
  end

  test "no page is stored in the place of another one" do
    %w[/404.html%2Fx/.. /%6Aa /j%61/qui-som //qui-som].each do |path|
      status, headers = Rails.application.call(Rack::MockRequest.env_for("/").merge("PATH_INFO" => path))

      assert_equal [200, "no-store"], [status, headers["cache-control"]], path
    end
  end

  private

  def header_after(status, headers, path: "/") = NoStoreByDefault.new(->(_) { [status, headers.dup, []] }).call({"PATH_INFO" => path}).second["cache-control"]
end
