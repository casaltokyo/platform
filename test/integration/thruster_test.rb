require "test_helper"
require "puma"
require "puma/server"
require "support/sample_photos"

# The real Thruster in front of the application, as in the image.
class ThrusterTest < ActionDispatch::IntegrationTest
  include SamplePhotos

  setup do
    @before = Rails.configuration.action_dispatch.x_sendfile_header
    Rails.configuration.action_dispatch.x_sendfile_header = "X-Sendfile"
    @puma = Puma::Server.new(method(:answer), nil, log_writer: Puma::LogWriter.null)
    target = @puma.add_tcp_listener("127.0.0.1", 0).addr[1]
    @puma.run
    @port = Addrinfo.tcp("127.0.0.1", 0).bind { it.local_address.ip_port }
    @thruster = spawn({"HTTP_PORT" => @port.to_s, "TARGET_PORT" => target.to_s, "CACHE_SIZE" => "0", "LOG_REQUESTS" => "false"}, "bin/thrust", "sleep", "60", chdir: Rails.root.to_s, out: File::NULL, err: File::NULL)
    wait_for_thruster
  end

  teardown do
    Process.kill "TERM", @thruster
    Process.wait @thruster
    @puma.stop true
    Rails.configuration.action_dispatch.x_sendfile_header = @before
  end

  test "a file is sent by Thruster, whole or in part, with the headers of the application" do
    video = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("0123456789" * 1000), filename: "a.mp4", service_name: StoredFile::PUBLIC)

    whole = ask(video.url)
    assert_equal ["200", "0123456789" * 1000, "10000"], [whole.code, whole.body, whole["content-length"]]
    part = ask(video.url, "Range" => "bytes=9998-")
    assert_equal ["206", "89", "bytes 9998-9999/10000"], [part.code, part.body, part["content-range"]]

    [whole, part].each do |answer|
      assert_equal ["video/mp4", "max-age=86400, public, s-maxage=2592000"], [answer["content-type"], answer["cache-control"]]
      assert_match(/t-fi-all/, answer["cache-tag"])
      assert_nil answer["x-sendfile"]
    end
    assert_equal ["200", "200"], @from_ruby.map(&:first).map(&:to_s)
    assert_equal [0, 0], @from_ruby.map(&:last), "Ruby read the file itself"
  end

  test "a part that is not in the file, and a file that Thruster cannot read, are not stored" do
    video = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("0123456789"), filename: "a.mp4", service_name: StoredFile::PUBLIC)
    beyond = ask(video.url, "Range" => "bytes=20-")
    File.chmod 0o000, public_disk.path_for(video.key)
    unreadable = ask(video.url)

    assert_equal %w[416 403], [beyond.code, unreadable.code]
    [beyond, unreadable].each { assert_no_match(/public/, it["cache-control"].to_s) }
  end

  test "a private file is not stored either way" do
    sign_in members(:anna)
    file = new_photo.original.attachment
    answer = ask(private_file_path(file), "Cookie" => cookies.to_hash.map { |name, value| "#{name}=#{CGI.escape value}" }.join("; "))

    assert_equal ["200", "no-store", "image/jpeg"], [answer.code, answer["cache-control"], answer["content-type"]]
    assert_equal file.download, answer.body.b
    assert_equal 0, @from_ruby.sole.last
  end

  private

  # In production the middleware has this from the configuration, which it reads only at the start.
  def answer(env)
    status, headers, body = Rails.application.call(env.merge("sendfile.type" => "X-Sendfile"))
    size = 0
    parts = body.respond_to?(:to_path) ? raise("Not left to Thruster") : [].tap { |list| body.each { |part| list << part } }
    parts.each { size += it.bytesize }
    body.close if body.respond_to?(:close)
    (@from_ruby ||= []) << [status, size]
    [status, headers, parts]
  end

  def ask(path, headers = {}) = Net::HTTP.start("127.0.0.1", @port) { it.get path, {"Host" => "www.example.com", "Accept-Encoding" => "identity", **headers} }

  def wait_for_thruster
    Timeout.timeout(10) do
      TCPSocket.new("127.0.0.1", @port).close
    rescue Errno::ECONNREFUSED
      sleep 0.05
      retry
    end
  end
end
