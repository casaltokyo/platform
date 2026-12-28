# Registers the commands of the bot in the server of one channel, and writes a message there. For the day that the keys
# exist, and after a change of the commands. The channel of the board gets nothing.
class DiscordTrial
  def self.run(channel, output: $stdout)
    gateway = DiscordGateway.current(part: nil)
    name, server = gateway.channel(channel)
    output.puts "The bot sees the channel “#{name}”."
    gateway.register DiscordInteraction.commands, server: server
    output.puts "Its commands are registered in that server: #{DiscordInteraction.commands.pluck(:name).join ", "}."
    gateway.post DiscordMessage.new(DiscordInteraction.text("trial")), channel:, nonce: SecureRandom.hex(12)
    output.puts "It wrote one message in “#{name}”. All of it worked."
    true
  rescue ApplicationGateway::Failure => error
    output.puts "FAILED: #{error.message}"
    false
  end
end
