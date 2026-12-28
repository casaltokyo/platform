require "test_helper"

class DiscordGatewayTest < ActiveSupport::TestCase
  API = "https://discord.com/api/v10"
  KEYS = {discord_application_id: "77", discord_bot_token: "a-bot-token", discord_channel_id: "5", discord_public_key: "x"}
  FILE = "https://cdn.discordapp.com/attachments/1/2/rebut.jpg?ex=1&is=2&hm=3"

  test "a message goes to the channel of the board, with what Discord asks for" do
    stub_request(:post, "#{API}/channels/5/messages").to_return_json(body: {id: "1"})
    ask { it.post DiscordMessage.new("Hola", buttons: [{label: "Obre", url: "https://example.com"}, {label: "Sí", id: "yes", style: 3}], mentioned: ["9"]), nonce: "abc" }

    assert_requested(:post, "#{API}/channels/5/messages", headers: {"Authorization" => "Bot a-bot-token", "User-Agent" => %r{\ADiscordBot \(http://example.com/, 1\)\z}}) do |request|
      assert_equal({"content" => "Hola", "allowed_mentions" => {"parse" => [], "users" => ["9"]}, "flags" => 4, "nonce" => "abc", "enforce_nonce" => true,
        "components" => [{"type" => 1, "components" => [{"type" => 2, "label" => "Obre", "url" => "https://example.com", "style" => 5}, {"type" => 2, "label" => "Sí", "custom_id" => "yes", "style" => 3}]}]}, JSON.parse(request.body))
    end
  end

  test "an answer goes to the address of its command, and its token never reaches the board" do
    address = "#{API}/webhooks/77/a-reply-token"
    stub_request(:post, address).to_return_json(body: {})
    ask { it.reply DiscordMessage.new("Hola", only_you: true), token: "a-reply-token" }
    assert_requested(:post, address) { JSON.parse(it.body)["flags"] == 68 }

    stub_request(:post, address).to_return_json(status: 401, body: {code: 50027, message: "Invalid Webhook Token"})
    error = assert_raises(ApplicationGateway::Refused) { ask { it.reply DiscordMessage.new("Hola"), token: "a-reply-token" } }
    assert_equal "discord.com: 401 50027 Invalid Webhook Token", error.message
  end

  test "too many messages, or a page of what stands in front of Discord, can be tried again" do
    [{status: 429, body: {message: "You are being rate limited.", retry_after: 1}.to_json, headers: {"Content-Type" => "application/json"}}, {status: 502, body: "<html>", headers: {"Content-Type" => "text/html"}}].each do |answer|
      stub_request(:get, "#{API}/channels/5").to_return(answer)
      assert_raises(ApplicationGateway::Unavailable) { ask { it.channel "5" } }
    end
  end

  test "the commands take the place of those that the server had" do
    stub_request(:get, "#{API}/channels/5").to_return_json(body: {name: "proves", guild_id: "900"})
    stub_request(:put, "#{API}/applications/77/guilds/900/commands").to_return_json(body: [])
    assert_equal %w[proves 900], ask { it.channel "5" }
    ask { it.register DiscordInteraction.commands, server: "900" }

    assert_requested(:put, "#{API}/applications/77/guilds/900/commands") { JSON.parse(it.body).pluck("name") == ["compte", "rebut", "Desa el rebut"] }
  end

  test "a file is copied without a key of ours" do
    stub_request(:get, FILE).to_return(body: "photo")
    assert_equal "photo", ask { |discord| discord.copy(FILE) { File.binread it.path } }
    assert_requested(:get, FILE) { !it.headers.key?("Authorization") }
  end

  test "only Discord's own store of files is asked, and nowhere that it leads to" do
    ["http://cdn.discordapp.com/attachments/1", "https://cdn.discordapp.com.example.com/attachments/1", "https://cdn.discordapp.com:8443/attachments/1", FILE.sub("//", "//somebody@"),
      "https://example.com/attachments/1", "https://cdn.discordapp.com/avatars/1", "https://discord.com/attachments/1", "file:///attachments/1"].each do |url|
      error = assert_raises(ApplicationGateway::Refused, url) { ask { |discord| discord.copy(url) { flunk } } }
      assert_equal "El fitxer no és a Discord.", error.message
    end

    stub_request(:get, FILE).to_return(status: 302, headers: {"Location" => "https://example.com/x"})
    assert_raises(ApplicationGateway::Refused) { ask { |discord| discord.copy(FILE) { flunk } } }
  end

  test "a file that is too large or takes too long is given up" do
    stub_request(:get, FILE).to_return(body: "x" * 11)
    with_constant(Photo::Arrival, :MOST_BYTES, 10) { assert_raises(ApplicationGateway::Refused) { ask { |discord| discord.copy(FILE) { flunk } } } }

    stub_request(:get, FILE).to_return { sleep 0.2 }
    with_constant(DiscordGateway, :LONGEST_COPY, 0.05) { assert_raises(ApplicationGateway::Unavailable) { ask { |discord| discord.copy(FILE) { flunk } } } }
  end

  private

  def ask = on_the_server(**KEYS) { yield DiscordGateway.current(part: :discord) }

  def with_constant(owner, name, value)
    before = owner.const_get(name)
    silence_warnings { owner.const_set name, value }
    yield
  ensure
    silence_warnings { owner.const_set name, before }
  end
end
