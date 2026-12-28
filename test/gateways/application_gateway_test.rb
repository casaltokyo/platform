require "test_helper"

class ApplicationGatewayTest < ActiveSupport::TestCase
  class Sample < ApplicationGateway
    self.keys = %i[sample_key]

    def ask = exchange(Net::HTTP::Get.new(URI("https://sample.example.com/"))).body
  end

  ADDRESS = "https://sample.example.com/"

  test "outside the server a fake answers" do
    assert_instance_of Fake::PostmarkGateway, PostmarkGateway.current(part: nil)
  end

  test "on the server the real class answers" do
    on_the_server(sample_key: "x") { assert_instance_of Sample, Sample.current(part: :newsletter) }
  end

  test "on the server a missing key refuses and is named" do
    on_the_server do
      error = assert_raises(ApplicationGateway::Refused) { Sample.current part: nil }
      assert_includes error.message, "sample_key"
    end
  end

  test "it refuses to act for a part that is off" do
    Part[:newsletter].switch_off

    on_the_server sample_key: "x" do
      error = assert_raises(ApplicationGateway::Refused) { Sample.current part: :newsletter }
      assert_includes error.message, "Butlletí"
    end
    assert_raises(ApplicationGateway::Refused) { PostmarkGateway.current part: :newsletter }
  end

  test "an answer is returned" do
    stub_request(:get, ADDRESS).to_return body: "hola"

    assert_equal "hola", Sample.new.ask
  end

  test "what may work later is told apart from what will not" do
    {408 => ApplicationGateway::Unavailable, 429 => ApplicationGateway::Unavailable, 500 => ApplicationGateway::Unavailable, 503 => ApplicationGateway::Unavailable,
     400 => ApplicationGateway::Refused, 401 => ApplicationGateway::Refused, 404 => ApplicationGateway::Refused}.each do |status, expected|
      stub_request(:get, ADDRESS).to_return status:, body: "somebody@example.com"
      error = assert_raises(expected) { Sample.new.ask }
      assert_equal "sample.example.com: #{status}", error.message
    end
  end

  test "a service that does not answer may answer later" do
    [Errno::ECONNREFUSED, Net::OpenTimeout, OpenSSL::SSL::SSLError, SocketError].each do |failure|
      stub_request(:get, ADDRESS).to_raise failure
      assert_raises(ApplicationGateway::Unavailable) { Sample.new.ask }
    end
  end

  test "a fake records what it is given, fails when told to and starts again empty" do
    folder = GoogleDriveGateway.current(part: nil).create_folder(name: "Fotos", parent: "root", mark: "m")
    assert_equal [{call: :create_folder, name: "Fotos", parent: "root"}], Fake::GoogleDriveGateway.sent

    Fake::GoogleDriveGateway.fail_with ApplicationGateway::Unavailable.new("no")
    assert_raises(ApplicationGateway::Unavailable) { GoogleDriveGateway.current(part: nil).list folder: folder.id }

    Fake.reset
    assert_empty GoogleDriveGateway.current(part: nil).list(folder: "root")
    assert_equal [:list], Fake::GoogleDriveGateway.sent.pluck(:call)
  end
end
