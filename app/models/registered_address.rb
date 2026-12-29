# Where the association is registered. Every issue of the newsletter must have it, and so must some legal texts.
# There is one, and only the board can say which.
class RegisteredAddress < ApplicationRecord
  # As the drafts of the legal texts ask for it.
  GAP = /[\[［]adreça registrada[\]］]/

  MISSING = "[adreça registrada]"

  has_settings :in_japanese, :in_latin_letters

  normalizes :in_japanese, :in_latin_letters, with: -> { it.squish }
  validates :in_japanese, :in_latin_letters, presence: true, length: {maximum: 200}, format: {without: Edition::GAP}

  after_save :write_in_legal_drafts

  def self.known? = exists?
  def self.current = first

  def in_language(language) = {"ca" => in_latin_letters, "ja" => in_japanese}.fetch(language.to_s)

  # Only what the stored HTML escapes: it has quotation marks and apostrophes as they are.
  def fill_in(html, language, instead_of: GAP) = html.gsub(instead_of) { in_language(language).encode(xml: :text) }

  private

  # Those that are published say what people read, so the board changes them itself.
  def write_in_legal_drafts
    before = {"ca" => in_latin_letters_before_last_save, "ja" => in_japanese_before_last_save}

    LegalText.find_each do |text|
      drafts = text.newest_editions.select(&:draft?)
      up_to_date = drafts.select { it.source && !it.outdated? }
      drafts.each do |draft|
        old = Regexp.union([GAP, before[draft.language]&.encode(xml: :text)].compact)
        words = draft.texts.transform_values { fill_in(it, draft.language, instead_of: old) }
        next if words == draft.texts

        # Its author stays: a draft that no member has saved goes on following its file.
        text.save_draft draft.language, seen: draft.mark, by: draft.saved_by, **draft.contents_with(words)
      end
      up_to_date.each { text.confirm_translation it.language, seen: text.newest_edition(it.language).mark, source: text.newest_edition(it.source.language).reading }
    end
  end
end
