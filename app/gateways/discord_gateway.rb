# The bot of the board on Discord: it writes in one channel, answers whoever used it, and copies the files that they
# sent.
class DiscordGateway < ApplicationGateway
  API = "https://discord.com/api/v10"

  # Where Discord keeps what somebody attaches.
  FILES_HOST = "cdn.discordapp.com"
  FILES_FOLDERS = %w[/attachments/ /ephemeral-attachments/]
  LONGEST_COPY = 60

  self.keys = %i[discord_application_id discord_bot_token discord_channel_id discord_public_key]
  self.longest_silence = 10

  def post(message, nonce:, channel: board_channel)
    ask Net::HTTP::Post, "/channels/#{channel}/messages", {**message.to_h, nonce:, enforce_nonce: true}
  end

  # To whoever used a command, with the token that came with it, which is good for some minutes.
  def reply(message, token:)
    ask Net::HTTP::Post, "/webhooks/#{application}/#{token}", message.to_h
  end

  # The name of the channel and the server that it is in.
  def channel(id) = ask(Net::HTTP::Get, "/channels/#{id}").values_at("name", "guild_id")

  # In place of those that the server had.
  def register(commands, server:)
    ask Net::HTTP::Put, "/applications/#{application}/guilds/#{server}/commands", commands
  end

  # Yields a file that is gone afterwards.
  def copy(url)
    address = URI.parse(url)
    raise Refused.because(:discord_other_place) unless of_discord?(address)

    Tempfile.create("discord", binmode: true) do |file|
      fetch address, file
      file.rewind
      yield file
    end
  end

  private

  def application = ServiceKeys[:discord_application_id]
  def board_channel = ServiceKeys[:discord_channel_id]

  def ask(method, path, content = nil)
    request = method.new(URI("#{API}#{path}"), "Authorization" => "Bot #{ServiceKeys[:discord_bot_token]}", "User-Agent" => "DiscordBot (#{Addressed.site}, 1)")
    if content
      request["Content-Type"] = "application/json"
      request.body = content.to_json
    end
    JSON.parse exchange(request).body
  end

  def of_discord?(address)
    address.is_a?(URI::HTTPS) && address.host == FILES_HOST && address.port == 443 && address.userinfo.nil? && address.path.start_with?(*FILES_FOLDERS)
  end

  # Without a key of ours. A redirect is refused like any other answer that is not the file.
  def fetch(address, file)
    Timeout.timeout(LONGEST_COPY) do
      exchange(Net::HTTP::Get.new(address)) do |answer|
        answer.ignore_eof = false
        answer.read_body do |piece|
          file.write piece
          raise Refused.because(:discord_file_too_large, megabytes: Photo::Arrival::MOST_BYTES / 1.megabyte) if file.pos > Photo::Arrival::MOST_BYTES
        end
      end
    end
  rescue Timeout::Error => error
    raise failure_to_reach(address.host, error)
  end

  # Its words never repeat what was sent.
  def explain(response)
    JSON.parse(response.body).values_at("code", "message").join(" ") if response.content_type == "application/json"
  end
end
