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

  test "a batch leaves in one request, and each answer is read" do
    stub_request(:post, "#{ADDRESS}/batch").to_return(body: [{ErrorCode: 0, MessageID: "m-1"}, {ErrorCode: 406, Message: "Inactive"}, {ErrorCode: 412, Message: "Pending"}].to_json)
    mails = %w[anna bernat carla].map { |name| mail(to: "#{name}@example.com", message_stream: "newsletter-general").tap { it.metadata = {"batch" => "b", "delivery" => name} } }
    answers = on_the_server(postmark_api_token: "token") { gateway.deliver_all(mails) }

    assert_equal ["m-1", nil, nil], answers.map(&:message_id)
    assert_equal [[true, false], [false, true], [false, false]], answers.map { [it.accepted?, it.undeliverable?] }
    assert_requested(:post, "#{ADDRESS}/batch") do |sent|
      first = JSON.parse(sent.body).first
      assert_equal ["newsletter-general", {"batch" => "b", "delivery" => "anna"}, false, "None"], first.values_at("MessageStream", "Metadata", "TrackOpens", "TrackLinks")
    end
  end

  test "nobody outside the allow list is written to in a batch either" do
    assert_raises(ApplicationGateway::Refused) { gateway.deliver_all [mail(to: "anna@example.com"), mail(to: "other@example.org")] }
    assert_empty Fake::PostmarkGateway.sent
  end

  test "a batch that may have arrived is told apart from one that did not" do
    batch = stub_request(:post, "#{ADDRESS}/batch")
    on_the_server postmark_api_token: "token" do
      {500 => true, 503 => true, 429 => false, 401 => false, 422 => false}.each do |status, lost|
        batch.to_return(status:, body: {ErrorCode: 1, Message: "No"}.to_json)
        assert_equal lost, lost?, status
      end
      batch.to_return(status: 503, body: {ErrorCode: 100, Message: "Maintenance"}.to_json)
      assert_not lost?
      {Net::OpenTimeout => false, Net::ReadTimeout => true, Errno::ECONNRESET => true, EOFError => true, Errno::ECONNREFUSED => false, SocketError => false}.each do |failure, lost|
        batch.to_raise failure
        assert_equal lost, lost?, failure
      end
    end
    assert_requested batch, times: 12
  end

  test "a batch is looked up by its number" do
    stub_request(:get, "https://api.postmarkapp.com/messages/outbound").with(query: {count: 500, offset: 0, messagestream: "newsletter-general", metadata_batch: "b"})
      .to_return(body: {TotalCount: 1, Messages: [{MessageID: "m-1", Metadata: {batch: "b", delivery: "d"}}]}.to_json)

    assert_equal({"d" => "m-1"}, on_the_server(postmark_api_token: "token") { gateway.find_batch("b", stream: "newsletter-general") })
  end

  test "an address is taken out of a stream, and back in" do
    lists = "https://api.postmarkapp.com/message-streams/newsletter-general/suppressions"
    on_the_server postmark_api_token: "token" do
      {suppress: [lists, "Suppressed"], allow: ["#{lists}/delete", "Deleted"]}.each do |call, (address, status)|
        request = stub_request(:post, address).with(body: {Suppressions: [{EmailAddress: "anna@example.com"}]}.to_json)
        request.to_return(body: {Suppressions: [{EmailAddress: "anna@example.com", Status: status}]}.to_json)
        gateway.public_send call, "anna@example.com", stream: "newsletter-general"
        assert_requested request

        request.to_return(body: {Suppressions: [{EmailAddress: "anna@example.com", Status: "Failed", Message: "anna@example.com"}]}.to_json)
        error = assert_raises(ApplicationGateway::Refused) { gateway.public_send call, "anna@example.com", stream: "newsletter-general" }
        assert_no_match(/anna/, error.message)
      end
    end
  end

  test "a stream that is missing is made, with our own page to leave and its webhook" do
    api = "https://api.postmarkapp.com"
    streams = stub_request(:get, "#{api}/message-streams").with(query: hash_including({})).to_return(body: {TotalCount: 1, MessageStreams: [{ID: "outbound"}]}.to_json)
    made = stub_request(:post, "#{api}/message-streams").to_return(body: {ID: "newsletter-general"}.to_json)
    hook = stub_request(:post, "#{api}/webhooks").to_return(body: {ID: 1}.to_json)
    prepare = -> { on_the_server(postmark_api_token: "token", postmark_webhook_password: "secret") { gateway.prepare_stream("newsletter-general", name: "General", hook: "https://example.com/hook") } }

    assert_equal ["stream made", "webhook made"], prepare.call
    assert_requested(:post, "#{api}/message-streams") { JSON.parse(it.body) == {"ID" => "newsletter-general", "Name" => "General", "MessageStreamType" => "Broadcasts", "SubscriptionManagementConfiguration" => {"UnsubscribeHandlingType" => "Custom"}} }
    assert_requested(:post, "#{api}/webhooks") do
      body = JSON.parse(it.body)
      assert_equal ["https://example.com/hook", "newsletter-general", {"Username" => "postmark", "Password" => "secret"}], body.values_at("Url", "MessageStream", "HttpAuth")
      assert_equal %w[Bounce SpamComplaint SubscriptionChange], body["Triggers"].select { |_, trigger| trigger["Enabled"] }.keys
    end

    streams.to_return(body: {TotalCount: 1, MessageStreams: [{ID: "newsletter-general"}]}.to_json)
    stub_request(:get, "#{api}/webhooks").with(query: hash_including("MessageStream" => "newsletter-general")).to_return(body: {Webhooks: [{ID: 7, Url: "https://example.com/hook"}]}.to_json)
    update = stub_request(:put, "#{api}/webhooks/7").with { JSON.parse(it.body).then { |body| body.dig("HttpAuth", "Password") == "secret" && body["Triggers"].size == 3 } }.to_return(body: {ID: 7}.to_json)
    assert_equal ["webhook updated"], prepare.call
    assert_requested update
    assert_requested made, times: 1
    assert_requested hook, times: 1
  end

  private

  def gateway = PostmarkGateway.current(part: nil)
  def mail(**) = Mail.new(from: "info@example.com", subject: "Prova", body: "Hola", **)

  def lost?
    gateway.deliver_all [mail(to: "anna@example.com")]
  rescue ApplicationGateway::Failure => error
    error.is_a? PostmarkGateway::AnswerLost
  end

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
