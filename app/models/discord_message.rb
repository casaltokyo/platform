# A message of the bot. Nobody is called by what its text says, only those in mentioned, and only_you shows it to
# the person who pressed or wrote something.
class DiscordMessage
  LINK, YES, NO = 5, 3, 4
  WITHOUT_PREVIEWS, ONLY_YOU = 1 << 2, 1 << 6

  # A button leads to a url, or has an id that comes back when it is pressed, and then a style.
  def initialize(text, buttons: [], mentioned: [], only_you: false)
    @text, @buttons, @mentioned, @only_you = text, buttons, mentioned, only_you
  end

  def to_h
    {content: @text, components: rows, allowed_mentions: {parse: [], users: @mentioned}, flags: WITHOUT_PREVIEWS | (@only_you ? ONLY_YOU : 0)}
  end

  private

  def rows = @buttons.any? ? [{type: 1, components: @buttons.map { button(**it) }}] : []

  def button(label:, url: nil, id: nil, style: LINK) = {type: 2, label:, url:, custom_id: id, style:}.compact
end
