# Writes a post for one social network in one language, from what the page of an activity says.
class Assistant::SocialText < Assistant::Task
  self.kind = :public
  self.fields = %i[network write_in longest phase title date place price sign_up text]

  self.structure = Assistant::Structure.new(text: {type: "string", description: "The post, as plain text, without the address of the page."})

  private

  def question = {**@fields, write_in: Assistant::Translation::LANGUAGES.fetch(@fields[:write_in]), glossary: glossary}

  def glossary
    language = (@fields[:write_in] == "ja") ? "ca" : "ja"
    GlossaryEntry.in_text(@fields.values_at(:title, :text).join("\n"), language:).map { it.slice(:catalan, :japanese, :note) }
  end

  # The platform puts the address of the page below. Any other must be one that the page has.
  def wrong_with(answer)
    return :ai_wrong_structure if answer[:text].blank? || answer[:text].length > SocialDraft::LONGEST_TEXT - 500

    :ai_other_links unless addresses(answer[:text]).all? { it.in? addresses(@fields.values.join("\n")) }
  end

  def addresses(text) = text.scan(Assistant::Translation::ADDRESS).map { it.sub(/[.,:;!?()']+\z/, "") }
end
