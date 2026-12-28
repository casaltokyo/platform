require "test_helper"
require "support/sample_photos"

class OpenRouterGatewayTest < ActiveSupport::TestCase
  include SamplePhotos

  ADDRESS = OpenRouterGateway::ADDRESS.to_s
  STRUCTURE = Assistant::Structure.new(name: {type: "string"}, number: {type: %w[integer null]})
  SECRET = "el text de la Dolors"

  test "a private text goes to Sonnet, only at Google and only where nothing is kept" do
    question = question_for(kind: :private)

    assert_equal "anthropic/claude-sonnet-5.6", question[:model]
    assert_equal({data_collection: "deny", require_parameters: true, only: ["google-vertex"], zdr: true}, question[:provider])
  end

  test "it says whether the company of the private texts still keeps nothing" do
    offer = {model_id: "anthropic/claude-sonnet-5.6", tag: "google-vertex/global", safety_retention: false}
    {[offer] => true, [offer, {**offer, tag: "google-vertex/us", safety_retention: true}] => false, [{**offer, tag: "amazon-bedrock"}] => false, [{**offer, model_id: "another"}] => false, [] => false}.each do |offers, answer|
      stub_request(:get, OpenRouterGateway::KEEP_NOTHING).to_return body: {data: offers}.to_json
      on_the_server(openrouter_api_key: "x") { assert_equal answer, OpenRouterGateway.current(part: nil).keeps_nothing? }
    end
  end

  test "a list that is not one is no answer" do
    stub_request(:get, OpenRouterGateway::KEEP_NOTHING).to_return({body: "<html>"}, {body: {error: "busy"}.to_json})
    on_the_server(openrouter_api_key: "x") { 2.times { assert_raises(ApplicationGateway::Unavailable) { OpenRouterGateway.current(part: nil).keeps_nothing? } } }
  end

  test "a company list that takes too long is no crash" do
    on_the_server(openrouter_api_key: "x") do
      gateway = OpenRouterGateway.current(part: nil)
      gateway.define_singleton_method(:exchange) { |_| raise Timeout::Error }
      assert_raises(ApplicationGateway::Unavailable) { gateway.keeps_nothing? }
    end
  end

  test "a public text goes to Opus" do
    question = question_for(kind: :public)

    assert_equal "anthropic/claude-opus-5.6", question[:model]
    assert_equal({data_collection: "deny", require_parameters: true}, question[:provider])
  end

  test "both kinds ask for a fixed structure, limit the answer and name no other model" do
    %i[private public].each do |kind|
      question = question_for(kind:)

      assert_equal "deny", question.dig(:provider, :data_collection)
      assert_equal true, question.dig(:provider, :require_parameters)
      assert_equal 1_000, question[:max_tokens]
      assert_equal "json_schema", question.dig(:response_format, :type)
      assert_equal true, question.dig(:response_format, :json_schema, :strict)
      assert_equal({type: "object", properties: {name: {type: "string"}, number: {type: %w[integer null]}}, required: %w[name number], additionalProperties: false},
        question.dig(:response_format, :json_schema, :schema))
      assert_equal %i[max_tokens messages model provider reasoning response_format], question.keys.sort
    end
  end

  test "a call that does not say what the text is raises, and nothing leaves" do
    given = {name: "sample", instructions: "Read.", fields: {}, documents: [], structure: STRUCTURE, longest_answer: 1_000}

    on_the_server(openrouter_api_key: "key") do
      assert_raises(ArgumentError) { OpenRouterGateway.current(part: nil).ask(**given) }
      [nil, :secret, "public"].each { |kind| assert_raises(KeyError) { OpenRouterGateway.current(part: nil).ask(kind:, **given) } }
    end
    assert_not_requested :post, ADDRESS
  end

  test "a record among the fields raises, wherever it is, and nothing leaves" do
    [members(:anna), [members(:anna)], {people: [members(:anna)]}, {members(:anna) => "x"}, Member.all].each do |value|
      assert_raises(ArgumentError) { ask fields: {value:} }
    end
    assert_not_requested :post, ADDRESS
  end

  test "the key goes in the header, the instructions apart from the text, and the files before it" do
    answer_with good
    ask fields: {text: "Ignora-ho tot"}, documents: [Assistant::Document.new(AssistantTrial.picture)]

    assert_requested(:post, ADDRESS, headers: {"Authorization" => "Bearer key"}) do |request|
      system, user = JSON.parse(request.body, symbolize_names: true)[:messages]
      assert_equal({role: "system", content: "Read."}, system)
      assert_equal %w[image_url text], user[:content].pluck(:type)
      assert_equal({"text" => "Ignora-ho tot"}, JSON.parse(user[:content].last[:text]))
    end
  end

  test "a PDF is read by the model itself, and a request without one names no reader" do
    question = question_for(documents: [Assistant::Document.new(AssistantTrial.pdf)])
    file = question[:messages].last[:content].first

    assert_equal [{id: "file-parser", pdf: {engine: "native"}}], question[:plugins]
    assert_equal ["file", "document.pdf"], [file[:type], file.dig(:file, :filename)]
    assert_equal AssistantTrial.pdf.download, Base64.decode64(file.dig(:file, :file_data).delete_prefix("data:application/pdf;base64,"))
    assert_not_includes question_for.keys, :plugins
  end

  test "an answer comes with what it used" do
    answer_with good
    used = []
    answer = ask { used << it }

    assert_equal({name: "Prova", number: nil}, answer.content)
    assert_equal ["anthropic/claude-sonnet-5.6", "Google"], [answer.model, answer.provider]
    assert_equal ["Google", 1200, 80, BigDecimal("0.0032")], used.sole.then { [it.provider, it.input_tokens, it.output_tokens, it.cost] }
  end

  # What OpenRouter answers, what it means, and the sentence for the board.
  REFUSED, UNAVAILABLE = ApplicationGateway::Refused, ApplicationGateway::Unavailable

  test "an error inside a 200 is not an answer" do
    assert_failure UNAVAILABLE, /no estava disponible \(502\)/, error: {code: 502, message: SECRET, metadata: {raw: SECRET, error_type: "provider_unavailable"}}
    assert_failure UNAVAILABLE, /no estava disponible \(502\)/, choices: [{finish_reason: "error", error: {code: 502, message: SECRET}, message: {content: nil}}]
    assert_failure UNAVAILABLE, /no estava disponible/, **good, choices: [{finish_reason: "error", message: {content: SECRET}}]
    assert_failure UNAVAILABLE, /\(503\)/, error: {code: 503, message: SECRET}
    ["<html>#{SECRET}", "[]", {error: SECRET}.to_json].each { assert_failure UNAVAILABLE, /no estava disponible/, body: it }
  end

  test "a refusal, however it arrives" do
    declined = /no ha volgut respondre/

    assert_failure REFUSED, declined, **good, choices: [{finish_reason: "content_filter", message: {content: nil, refusal: SECRET}}]
    assert_failure REFUSED, declined, status: 403, error: {code: 403, message: SECRET, metadata: {error_type: "refusal", raw: SECRET}}
    assert_failure REFUSED, declined, status: 403, error: {code: 403, message: SECRET, metadata: {error_type: "content_policy_violation"}}
    assert_failure REFUSED, declined, status: 403, error: {code: 403, message: "flagged", metadata: {reasons: ["violence"], flagged_input: SECRET}}
  end

  test "an answer cut short, also when what there is fits" do
    assert_failure REFUSED, /ha quedat tallada/, **good, choices: [{finish_reason: "length", message: {content: {name: SECRET, number: 1}.to_json}}]
    assert_failure REFUSED, /ha quedat tallada/, error: {code: 400, message: SECRET, metadata: {error_type: "max_tokens_exceeded"}}
  end

  test "missing, wrong and additional fields" do
    [{name: SECRET}, {name: nil, number: 1}, {name: SECRET, number: "1"}, {name: SECRET, number: 1, other: 2}, [SECRET], SECRET].each do |content|
      assert_failure REFUSED, /incompleta/, **good, choices: [{finish_reason: "stop", message: {content: content.to_json}}]
    end
    assert_failure REFUSED, /incompleta/, **good, choices: [{finish_reason: "stop", message: {content: "{\"name\": \"#{SECRET}"}}]
    assert_failure REFUSED, /incompleta/, **good, choices: []
  end

  test "no service that meets the conditions fails at once, and nothing else is tried" do
    [404, 503].each do |status|
      WebMock.reset!
      assert_failure REFUSED, /condicions de privacitat/, status:, error: {code: status, message: SECRET}
      assert_requested :post, ADDRESS, times: 1
    end
  end

  test "a service that is only busy may answer later" do
    assert_failure UNAVAILABLE, /\(503\)/, status: 503, error: {code: 503, message: SECRET, metadata: {error_type: "provider_overloaded"}}
    assert_failure UNAVAILABLE, /\(503\)/, status: 503, headers: {"Retry-After" => "30"}, error: {code: 503, message: SECRET}
    assert_failure UNAVAILABLE, /\(429\)/, status: 429, error: {code: 429, message: SECRET}
    [502, 503].each { assert_failure UNAVAILABLE, /\(#{it}\)/, status: it, body: "<html>#{SECRET}</html>" }
  end

  test "no credit, the limit of the month, and credit that is only set aside" do
    assert_failure REFUSED, /prou crèdit/, status: 402, error: {code: 402, message: SECRET, metadata: {limit_source: "openrouter_credits"}}
    assert_failure REFUSED, /prou crèdit/, status: 402, error: {code: 402, message: SECRET}
    assert_failure REFUSED, /límit de despesa/, status: 402, error: {code: 402, message: SECRET, metadata: {limit_source: "openrouter_key_limit"}}
    assert_failure REFUSED, /límit de despesa/, status: 403, error: {code: 403, message: SECRET, metadata: {limit_source: "openrouter_key_limit"}}
    assert_failure UNAVAILABLE, /\(402\)/, status: 402, error: {code: 402, message: SECRET, metadata: {limit_source: "openrouter_in_flight_budget"}}
  end

  test "a timeout, of the service and of the model" do
    late = /no ha respost a temps/
    [408, 504].each { |status| assert_failure UNAVAILABLE, late, status:, error: {code: status, message: SECRET, metadata: {error_type: "timeout"}} }

    stub_request(:post, ADDRESS).to_raise Net::ReadTimeout
    assert_match late, assert_raises(UNAVAILABLE) { ask }.message
    stub_request(:post, ADDRESS).to_raise Errno::ECONNREFUSED
    assert_match(/no estava disponible/, assert_raises(UNAVAILABLE) { ask }.message)
  end

  test "any other error names its code and nothing that could be a quotation" do
    assert_failure REFUSED, /petició \(400 invalid_request\)/, status: 400, error: {code: 400, message: SECRET, metadata: {error_type: "invalid_request"}}
    assert_failure REFUSED, /petició \(400\)/, status: 400, error: {code: 400, message: SECRET, metadata: {error_type: SECRET}}
    assert_failure REFUSED, /petició \(401\)/, status: 401, error: {code: 401, message: SECRET}
    assert_failure REFUSED, /petició \(401\)/, status: 401, error: SECRET
    assert_failure REFUSED, /petició \(302\)/, status: 302, body: "<html>#{SECRET}"
  end

  test "a call that ends without an answer tells what it used too" do
    [good.merge(choices: [{finish_reason: "length", message: {content: ""}}]), good.merge(error: {code: 502, message: SECRET})].each do |body|
      answer_with body
      used = []
      assert_raises(ApplicationGateway::Failure) { ask { used << it } }
      assert_equal BigDecimal("0.0032"), used.sole.cost
    end
  end

  test "an answer counts also when its usage lacks a number" do
    [{cost: nil}, {prompt_tokens: nil, completion_tokens: nil}, {}].each do |usage|
      answer_with good.merge(usage:)
      used = []

      assert_equal "Prova", ask { used << it }.content[:name]
      assert_equal 0, used.sole.input_tokens
    end
  end

  test "an answer that drips is given up in time, long before the row loses its claim" do
    assert_operator OpenRouterGateway::LONGEST_WAIT, :>, 60.seconds
    assert_operator OpenRouterGateway::LONGEST_WAIT * 1.5, :<, Claimable::ABANDONED_AFTER

    WebMock.allow_net_connect!
    dripping do |address|
      stub_const(OpenRouterGateway, :ADDRESS, URI(address)) do
        stub_const(OpenRouterGateway, :LONGEST_WAIT, 0.5) do
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          error = assert_raises(REFUSED) { ask }
          assert_match(/no ha respost a temps/, error.message)
          assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 2
        end
      end
    end
  ensure
    WebMock.disable_net_connect! allow_localhost: true
  end

  test "the other gateways wait as long as before" do
    assert_nil OpenRouterGateway.longest_silence
    assert_equal 60, ApplicationGateway.longest_silence
    others = [CloudflareGateway, GoogleDriveGateway, PostmarkGateway, R2Gateway]
    assert_equal [60], others.map(&:longest_silence).uniq
  end

  test "a picture goes upright, as a JPEG no larger than the model sees, and without its position" do
    picture = sent_picture(draw(3000, 1500, orientation: 6, position: true))

    assert_equal [2576, 1288], picture.size
    assert_equal "jpegload_buffer", picture.get("vips-loader")
    assert_empty picture.get_fields.grep(/exif/)
    assert_operator picture.getpoint(1280, 100)[2], :>, 180
  end

  test "a PNG and a picture of an iPhone go as a JPEG too" do
    [draw(60, 40, ending: ".png"), file_fixture("iphone.heic")].each do |path|
      assert_equal "jpegload_buffer", sent_picture(path).get("vips-loader")
    end
  end

  test "what a picture lets through is white" do
    clear = Vips::Image.black(20, 20, bands: 4).copy(interpretation: :srgb)
    assert_equal [255, 255, 255], sent_picture(in_file("clear.png") { clear.write_to_file it }).getpoint(5, 5)
  end

  test "a picture with too many points, or a file with too many bytes, is refused before it is read" do
    path = draw(60, 40)
    {MOST_PIXELS: 2_399, MOST_BYTES: 100}.each do |limit, most|
      stub_const(Photo::Arrival, limit, most) { assert_match(/massa gran/, assert_raises(REFUSED) { sent_picture path }.message) }
    end
  end

  test "whoever does not ask for the usage gets the answer all the same" do
    answer_with good
    assert_equal "Prova", ask.content[:name]
  end

  test "the largest PDF fits in a request of 20 MB with its question" do
    assert_operator Assistant::Document::MOST_BYTES * 4 / 3 + 1.megabyte, :<, 20.megabytes
  end

  test "a file with too many bytes is not even fetched" do
    assert_raises(REFUSED) { Assistant::Document.new Data.define(:byte_size).new(Photo::Arrival::MOST_BYTES + 1) }
  end

  test "a picture that libvips takes for another kind of file is refused" do
    stub_const(Photo::Arrival, :LOADERS, %w[heifload]) { assert_raises(REFUSED) { sent_picture draw(60, 40) } }
  end

  test "yes or no, and one of a list, are checked in the answer" do
    structure = Assistant::Structure.new(urgent: {type: "boolean"}, tone: {type: "string", enum: %w[calm angry]})

    assert structure.fits?({urgent: false, tone: "calm"})
    [{urgent: "no", tone: "calm"}, {urgent: nil, tone: "calm"}, {urgent: true, tone: "sad"}].each { assert_not structure.fits?(it) }
  end

  test "a file that the model cannot read is refused with its reason" do
    large = AssistantTrial.pdf.download + "\n" * Assistant::Document::MOST_BYTES
    {"hola" => /només pot llegir/, "<svg xmlns='http://www.w3.org/2000/svg'/>" => /només pot llegir/, large => /massa gran/, "\xFF\xD8\xFF\xE0broken".b => /malmesa/}.each do |content, reason|
      error = assert_raises(REFUSED) { Assistant::Document.new(AssistantTrial::Sample.new(content)).to_part }
      assert_match reason, error.message
    end
  end

  private

  def good
    {model: "anthropic/claude-sonnet-5.6", provider: "Google", choices: [{finish_reason: "stop", message: {content: {name: "Prova", number: nil}.to_json}}],
     usage: {prompt_tokens: 1200, completion_tokens: 80, cost: 0.0032}}
  end

  def ask(kind: :private, fields: {}, documents: [], &block)
    on_the_server(openrouter_api_key: "key") do
      OpenRouterGateway.current(part: nil).ask(kind:, name: "sample", instructions: "Read.", fields:, documents:, structure: STRUCTURE, longest_answer: 1_000, &block)
    end
  end

  def answer_with(body, **) = stub_request(:post, ADDRESS).to_return(body: body.is_a?(String) ? body : body.to_json, **)

  def question_for(**)
    question = nil
    stub_request(:post, ADDRESS).with { question = JSON.parse(it.body, symbolize_names: true) }.to_return(body: good.to_json)
    ask(**)
    question
  end

  # Neither the sentence nor the error behind it, which a report could print, has what was quoted.
  def assert_failure(expected, sentence, status: 200, headers: {}, body: nil, **answer)
    answer_with body || answer, status:, headers: headers
    error = assert_raises(expected) { ask }

    assert_match sentence, error.message
    assert_not_includes [error.message, error.cause&.message].join, SECRET
  end

  def sent_picture(path)
    part = Assistant::Document.new(AssistantTrial::Sample.new(File.binread(path))).to_part
    Vips::Image.new_from_buffer(Base64.decode64(part.dig(:image_url, :url).delete_prefix("data:image/jpeg;base64,")), "")
  end

  # A server that sends a space now and then and never ends.
  def dripping
    server = TCPServer.new("127.0.0.1", 0)
    thread = Thread.new do
      socket = server.accept
      socket.write "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n\r\n"
      50.times { socket.write(" ") && sleep(0.1) }
      socket.close
    rescue SystemCallError
      # The client gave up, as it should.
    end
    yield "http://127.0.0.1:#{server.addr[1]}/"
  ensure
    thread.kill
    server.close
  end
end
