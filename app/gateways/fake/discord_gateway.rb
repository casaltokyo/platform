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

  private

  def application = "1"
  def board_channel = "1"

  def ask(method, path, content = nil)
    record method::METHOD, path:, content: content
    CHANNEL
  end

  def fetch(address, file)
    record :fetch, address: address.to_s
    file.write files.fetch(address.to_s) { raise ApplicationGateway::Refused, "#{address.host}: 404" }
  end
end
