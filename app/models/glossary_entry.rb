# A word in Catalan with the Japanese that the Casal uses for it.
class GlossaryEntry < ApplicationRecord
  FILE = Rails.root.join("config/glossary.yml")

  normalizes :catalan, :japanese, with: -> { it.unicode_normalize(:nfc).squish }
  normalizes :note, with: -> { it.squish.presence }

  before_validation -> { self.key = catalan&.downcase }

  validates :catalan, :japanese, presence: true, length: {maximum: 100}
  validates :note, length: {maximum: 300}
  validate { errors.add :catalan, :taken if self.class.where(key:).where.not(id:).exists? }

  class << self
    # In the order of the alphabet, which a database without Catalan does not know.
    def in_order = all.sort_by { [I18n.transliterate(it.key), it.key] }

    # Accents do not matter: a member types the word to find it.
    def search(text)
      wanted = fold(text)
      in_order.select { |entry| [entry.catalan, entry.japanese, entry.note].any? { fold(it.to_s).include? wanted } }
    end

    # Those whose word is in a text, which can be HTML.
    def in_text(text, language:)
      plain = CGI.unescapeHTML(text.gsub(/<[^>]*>/, " ")).unicode_normalize(:nfc)
      return in_order.select { plain.include? it.japanese } if language == "ja"

      words = CatalanWords.new(plain)
      in_order.select { words.include? it.catalan }
    end

    # Adds the words of the file and keeps the entries that exist, which a member may have corrected.
    # Gives how many it added.
    def load_file(path = FILE)
      rows = YAML.safe_load_file(path)
      transaction do
        rows.count do |row|
          entry = new(row)
          entry.validate
          next if where(key: entry.key).exists?

          entry.save!
        end
      end
    end

    private

    # Not I18n.transliterate, which turns Japanese into question marks.
    def fold(text) = text.unicode_normalize(:nfd).gsub(/[\u0300-\u036f]/, "").downcase
  end
end
