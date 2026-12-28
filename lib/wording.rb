# Every sentence that the platform itself says to visitors, in its pages, forms and mails, with its English for a person
# who approves them all and does not read Japanese. The sentences are in config/locales, a file for each part. What the
# board writes, such as the legal texts, is not here.
class Wording
  FOLDER = Rails.root.join("config/wording")
  LOCALES = Rails.root.join("config/locales")
  # The workspace is only for members.
  OUTSIDE = /\Agestio\./

  Sentence = Data.define(:key, :part, :catalan, :japanese, :english, :approved) do
    def original = Wording.mark_of(catalan, japanese)
    def mark = Wording.mark_of(catalan, japanese, english)
    def new? = approved != mark
  end

  Missing = Class.new(StandardError)
  Changed = Class.new(StandardError)

  class << self
    def mark_of(*texts) = Digest::SHA256.hexdigest(texts.to_json).first(12)
  end

  def initialize(locales: LOCALES, folder: FOLDER)
    @locales = locales
    @english, @approved = %w[english approved].map { folder.join("#{it}.yml") }
  end

  def sentences
    @_sentences ||= originals.map do |key, (part, catalan, japanese)|
      Sentence.new(key:, part:, catalan:, japanese:, english: english_of(key, Wording.mark_of(catalan, japanese)), approved: approved[key])
    end
  end

  def waiting = sentences.select(&:new?)
  def without_english = sentences.reject(&:english)

  # Of all that the page shows, so that nobody approves what they did not see.
  def mark = Wording.mark_of(*sentences.map { [it.key, it.mark] })

  # Leaves an empty place for each sentence that has none, or whose original has changed.
  def prepare_english
    write @english, sentences.to_h { |sentence| [sentence.key, {"of" => sentence.original, "en" => sentence.english}] }
  end

  def approve(seen)
    raise Missing, "#{without_english.size} sentences have no English. Run wording:english, and write them in #{@english.basename}." if without_english.any?
    raise Changed, "The sentences are not those of that page any more. Make the page again." unless seen == mark

    write @approved, sentences.to_h { [it.key, it.mark] }
  end

  def page
    ERB.new(Rails.root.join("lib/wording/page.html.erb").read, trim_mode: "-").result_with_hash(wording: self, h: ERB::Util.method(:html_escape))
  end

  private

  # key => [part, catalan, japanese]. A sentence with one form for each number has an entry for each.
  def originals
    @locales.glob("*.{ca,ja}.yml").sort.each_with_object({}) do |file, all|
      part, language, = file.basename.to_s.split(".")
      flat(YAML.load_file(file).fetch(language)).each do |key, text|
        next if key.match? OUTSIDE
        (all[key] ||= [part, nil, nil])[%w[ca ja].index(language) + 1] = text
      end
    end.sort_by { |key, (part, *)| [part, key] }.to_h
  end

  def flat(tree, above = nil)
    tree.each_with_object({}) do |(name, inside), all|
      key = [above, name].compact.join(".")
      inside.is_a?(Hash) ? all.merge!(flat(inside, key)) : all[key] = Array(inside).join("\n")
    end
  end

  def english_of(key, original) = english[key]&.then { it["en"].presence if it["of"] == original }

  def english = @_english ||= YAML.load_file(@english)
  def approved = @_approved ||= YAML.load_file(@approved)

  def write(file, entries)
    file.write YAML.dump(entries.sort.to_h, line_width: -1)
    @_sentences = @_english = @_approved = nil
  end
end
