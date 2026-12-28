# What somebody does with the bot. Discord shows the answer to that person, so there is no event to keep for later.
class Hooks::DiscordController < Hooks::BaseController
  def create = render(json: DiscordInteraction.new(params.to_unsafe_h).answer)

  private

  def authentic? = discord_signature?(:discord_public_key)
end
