require "test_helper"
require "mail"

class PostmarkGatewayTest < ActiveSupport::TestCase
  ADDRESS = "https://api.postmarkapp.com/email"

  setup { @list = Rails.configuration.x.mail_allow_list }
  teardown { Rails.configuration.x.mail_allow_list = @list }

  test "outside the server, mail leaves only to the allow list" do
    allow "tester@example.org", "@example.com"

    deliver to: "Tester@example.org"
    deliver to: "Anna <anna@example.com>"
    assert_equal 2, Fake::PostmarkGateway.sent.size

    error = assert_raises(ApplicationGateway::Refused) { deliver to: "other@example.org" }
    assert_includes error.message, "…@example.org"
    assert_not_includes error.message, "other"
    assert_equal 2, Fake::PostmarkGateway.sent.size
  end

  test "a copy to somebody outside the allow list is refused too" do
    %i[cc bcc].each do |field|
      assert_raises(ApplicationGateway::Refused) { deliver(**{:to => "anna@example.com", field => "other@example.org"}) }
    end
    assert_empty Fake::PostmarkGateway.sent
  end

  test "an address that cannot be read is refused" do
    ["other@example.org, anna@example.com <", "other@example.org, Anna Prova <", "@example.com"].each do |address|
      error = assert_raises(ApplicationGateway::Refused) { deliver to: address }
      assert_no_match(/anna|other/i, error.message)
    end
    assert_empty Fake::PostmarkGateway.sent
  end

  test "on the server, mail reaches everybody only with the public site and its own switch on" do
    request = answer 200, MessageID: "m-1"

    on_the_server postmark_api_token: "token" do
      assert_equal "m-1", deliver(to: "other@example.org")
      WebMock.reset_executed_requests!

      [%i[public_site], %i[mail_to_everybody], %i[public_site mail_to_everybody]].each do |off|
        off.each { Part[it].switch_off }
        assert_raises(ApplicationGateway::Refused) { deliver to: "other@example.org" }
        assert_not_requested request
        off.each { Part[it].switch_on }
      end
    end
  end

  test "on the server without a key, no mail leaves and the key is named" do
    request = stub_request(:any, /./)

    on_the_server do
      error = assert_raises(ApplicationGateway::Refused) { deliver to: "anna@example.com" }
      assert_includes error.message, "postmark_api_token"
    end
    assert_not_requested request
  end

  test "before that, a member gets mail and somebody who was removed does not" do
    allow "@example.com"
    member = Member.create! name: "Dolors Prova", email_address: "dolors@example.org"

    deliver to: "Dolors <Dolors@example.org>"
    assert_equal 1, Fake::PostmarkGateway.sent.size

    member.remove by: members(:anna)
    assert_raises(ApplicationGateway::Refused) { deliver to: "dolors@example.org" }
  end

  test "a message leaves whole, with tracking off" do
    answer 200, MessageID: "m-1"

    on_the_server postmark_api_token: "token" do
      deliver to: "Anna <anna@example.com>", reply_to: "info@example.com", attachment: true
    end

    assert_requested(:post, ADDRESS, headers: {"X-Postmark-Server-Token" => "token"}) do |sent|
      body = JSON.parse(sent.body)
      assert_equal "Anna <anna@example.com>", body["To"]
      assert_equal "info@example.com", body["ReplyTo"]
      assert_equal "Hola", body["TextBody"]
      assert_equal ["a.txt", Base64.strict_encode64("contingut")], body["Attachments"].sole.values_at("Name", "Content").map(&:strip)
      assert_equal [false, "None"], body.values_at("TrackOpens", "TrackLinks")
    end
  end

  test "Postmark's refusals are told apart from what may work later" do
    on_the_server postmark_api_token: "token" do
      {
        [401, 10] => ["InvalidApiKeyError 401", ApplicationGateway::Refused],
        [422, 300] => ["InvalidEmailRequestError 300", PostmarkGateway::Undeliverable],
        [422, 406] => ["InactiveRecipientError 406", PostmarkGateway::Undeliverable]
      }.each do |(status, code), (name, kind)|
        answer status, ErrorCode: code, Message: "Invalid 'To' address: Anna Prova <anna@example.com>."
        error = assert_raises(ApplicationGateway::Refused) { deliver to: "anna@example.com" }
        assert_equal ["Postmark: #{name}", kind], [error.message, error.class]
      end
      [429, 500, 503].each do |status|
        answer status, Message: "Later"
        assert_raises(ApplicationGateway::Unavailable) { deliver to: "anna@example.com" }
      end
      [Errno::ECONNREFUSED, Net::ReadTimeout, OpenSSL::SSL::SSLError].each do |failure|
        stub_request(:post, ADDRESS).to_raise failure
        assert_raises(ApplicationGateway::Unavailable) { deliver to: "anna@example.com" }
      end
    end
  end

  private

  def allow(*addresses)
    Rails.configuration.x.mail_allow_list = addresses
  end

  def answer(status, **body) = stub_request(:post, ADDRESS).to_return(status:, body: body.to_json)

  def deliver(attachment: false, **fields)
    mail = Mail.new(from: "info@example.com", subject: "Prova", body: "Hola", **fields)
    mail.add_file filename: "a.txt", content: "contingut" if attachment
    PostmarkGateway.current(part: nil).deliver mail
  end
end
