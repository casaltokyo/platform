# Translates the texts of one record, each by its name. texts is a hash, and into is the language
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

  ADDRESS = %r{(?:https?://|www\.)[\w\-.~:/?#@!$&'()*+,;=%]*|[\w.+-]+@[\w-]+(?:\.[\w-]+)+}i

  # With letters of any language. Only Catalan, which puts a space after it, says where such an address ends.
  WHOLE_ADDRESS = %r{(?:https?://|www\.)(?:(?!https?://)[[:word:]·\-.~:/?#@!$&'()*+,;=%])*}i

  Reading = Data.define(:words, :links)

  def self.addresses_in(text, pattern = ADDRESS) = text.scan(pattern).map { it.sub(/[.,:;!?()']+\z/, "") }

  # The texts of a proposal's answer, by name.
  def self.texts_in(answer) = answer.fetch("texts").to_h { it.values_at("name", "text") }

  def initialize(given)
    super
    LANGUAGES.fetch @fields[:into]
  end

  def ask(...)
    raise ApplicationGateway::Refused.because(:ai_no_text) if @fields[:texts].empty?
    super
  end

  private

  def question
    texts = @fields[:texts].map { |name, text| {name:, text:} }
    {translate_into: LANGUAGES.fetch(@fields[:into]), glossary: glossary.map { it.slice(:catalan, :japanese, :note) }, texts:}
  end

  def glossary = GlossaryEntry.in_text(@fields[:texts].values.join("\n"), language: (LANGUAGES.keys - [@fields[:into]]).sole)

  def wrong_with(answer)
    given = @fields[:texts].stringify_keys
    return :ai_wrong_structure unless answer[:texts].pluck(:name).sort == given.keys.sort

    pairs = answer[:texts].map { [read(it[:name], given[it[:name]]), read(it[:name], it[:text])] }
    return :ai_wrong_structure unless pairs.all? { |source, translation| source.words.blank? == translation.words.blank? }
    return :ai_wrong_structure if answer[:texts].any? { it[:name] == "title" && it[:text].length > Edition::LONGEST_TITLE }

    :ai_other_links unless pairs.all? { |source, translation| source.links == translation.links && same_addresses?(source, translation) }
  end

  # As it will be kept: a body is cleaned HTML, and all the others are plain text, where a tag is shown as
  # it was written. An address at the end of a paragraph does not run into the next one.
  def read(name, text)
    return Reading.new(words: text.to_s, links: []) unless name.end_with?("body")

    html = Nokogiri::HTML5.fragment(Block::Text.as_written(text).gsub(Block::Text::BLOCK_TAGS) { " #{it}" })
    # With whether a visitor sees them: one without words must not appear, nor take the place of another.
    # In any order, because the order of the words changes with the language.
    Reading.new(words: html.text, links: html.css("a[href]").map { [it["href"].strip, it.text.present?.to_s] }.sort)
  end

  # Those that a visitor reads. One can be said once where it was said twice.
  def same_addresses?(source, translation)
    catalan, japanese = (@fields[:into] == "ja") ? [source, translation] : [translation, source]
    whole = addresses(catalan, WHOLE_ADDRESS)
    addresses(source) == addresses(translation) && whole.all? { japanese.words.include? it } &&
      addresses(japanese, WHOLE_ADDRESS).all? { it.match? %r{\A#{Regexp.union(whole)}(?![.:@]?[\w/?#%=&~+-])} }
  end

  def addresses(reading, pattern = ADDRESS) = self.class.addresses_in(reading.words, pattern).uniq.sort
end
