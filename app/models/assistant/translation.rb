# Translates the texts of one page or post, each by its name. texts is a hash, and into is the language
# they go to, "ca" or "ja".
class Assistant::Translation < Assistant::Task
  self.kind = :public
  self.fields = %i[into texts]
  self.longest_answer = 20_000

  # A list and not a field for each name, so that every request has the same structure: a new one has to
  # be prepared before the model starts.
  self.structure = Assistant::Structure.new(
    texts: {type: "array", items: {type: "object", properties: {
      name: {type: "string", description: "The name of the text, exactly as given."},
      text: {type: "string", description: "The translation of that text."}
    }}}
  )

  LANGUAGES = {"ca" => "Catalan", "ja" => "Japanese"}

  # The answer as it was asked for, by name.
  def self.texts_in(answer) = answer.fetch("texts").to_h { it.values_at("name", "text") }

  private

  def question
    texts = @fields[:texts].map { |name, text| {name:, text:} }
    {translate_into: LANGUAGES.fetch(@fields[:into]), glossary: glossary.map { it.slice(:catalan, :japanese, :note) }, texts:}
  end

  def glossary = GlossaryEntry.in_text(@fields[:texts].values.join("\n"), language: (LANGUAGES.keys - [@fields[:into]]).sole)

  def complete?(answer)
    answer[:texts].pluck(:name).sort == @fields[:texts].keys.map(&:to_s).sort &&
      answer[:texts].all? { it[:text].present? || @fields[:texts].stringify_keys[it[:name]].blank? }
  end
end
