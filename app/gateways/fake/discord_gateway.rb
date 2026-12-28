# Keeps what the bot wrote in sent. files holds the content of each address that somebody attached.
class Fake::DiscordGateway < DiscordGateway
  include Fake::Recorder

  CHANNEL = {"name" => "junta", "guild_id" => "900"}

  class_attribute :files, default: {}

  def self.reset
    super
    self.files = {}
  end

  # Of the channel, without the answers to somebody.
  def self.posts = sent.select { it[:path].to_s.end_with? "/messages" }.pluck(:content)
  def self.replies = sent.select { it[:path].to_s.start_with? "/webhooks/" }.pluck(:content)

  def post(message, nonce:, channel: "1") = super
  def reply(message, token:) = ask(Net::HTTP::Post, "/webhooks/1/#{token}", message.to_h)
  def register(commands, server:) = ask(Net::HTTP::Put, "/applications/1/guilds/#{server}/commands", commands)

  private

  def ask(method, path, content = nil)
    record method::METHOD, path:, content: content
    CHANNEL
  end

  def fetch(address, file)
    record :fetch, address: address.to_s
    file.write files.fetch(address.to_s) { raise ApplicationGateway::Refused, "#{address.host}: 404" }
  end
end
