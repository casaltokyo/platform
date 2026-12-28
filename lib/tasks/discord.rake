namespace :discord do
  desc "Register the commands of the bot and write one message in a channel for trying (needs the keys)"
  task :try, [:channel] => :environment do |_, given|
    # Also away from the server: the stand-in would prove nothing.
    before = Rails.configuration.x.live_services
    Rails.configuration.x.live_services = true
    missing = ServiceKeys.missing(DiscordGateway.keys)
    abort "Nothing was asked. Missing keys: #{missing.join ", "}" if missing.any?
    abort "Nothing was asked. Say in which channel: bin/rails \"discord:try[CHANNEL_ID]\"" unless given[:channel]&.match?(/\A\d+\z/)
    abort "Not everything worked." unless DiscordTrial.run(given[:channel])
  ensure
    Rails.configuration.x.live_services = before
  end
end
