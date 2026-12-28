require "test_helper"
require "rake"

class DiscordTaskTest < ActiveSupport::TestCase
  API = "https://discord.com/api/v10"
  KEYS = {discord_application_id: "77", discord_bot_token: "x", discord_channel_id: "5", discord_public_key: "x"}

  setup { Rails.application.load_tasks unless Rake::Task.task_defined?("discord:try") }

  test "it registers the commands and writes in the channel for trying alone, also while the part is off" do
    Part[:discord].switch_off
    stub_request(:get, "#{API}/channels/8").to_return_json(body: {name: "proves", guild_id: "900"})
    stub_request(:put, "#{API}/applications/77/guilds/900/commands").to_return_json(body: [])
    stub_request(:post, "#{API}/channels/8/messages").to_return_json(body: {id: "1"})
    output, = with_keys(**KEYS) { capture_io { try "8" } }

    assert_includes output, "It wrote one message in “proves”. All of it worked."
    assert_requested(:post, "#{API}/channels/8/messages") { JSON.parse(it.body)["content"].start_with? "Prova" }
    assert_requested :put, "#{API}/applications/77/guilds/900/commands"
  end

  test "a refusal is said" do
    stub_request(:get, "#{API}/channels/8").to_return_json(status: 403, body: {code: 50001, message: "Missing Access"})
    output, = with_keys(**KEYS) { capture_io { assert_raises(SystemExit) { try "8" } } }
    assert_includes output, "FAILED: discord.com: 403 50001 Missing Access"
  end

  test "without the keys or a channel nothing is asked, and never the stand-in" do
    assert_includes with_keys { capture_io { assert_raises(SystemExit) { try "8" } } }.last, "discord_bot_token"
    [nil, "junta"].each { |channel| assert_includes with_keys(**KEYS) { capture_io { assert_raises(SystemExit) { try channel } } }.last, "Say in which channel" }
    assert_empty Fake::DiscordGateway.sent
    assert_not Rails.configuration.x.live_services
  end

  private

  def try(channel) = Rake::Task["discord:try"].execute(Rake::TaskArguments.new([:channel], [channel]))
end
