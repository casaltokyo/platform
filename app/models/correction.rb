# Some words of a text of the old site that are wrong, and the ones that take their place. Whoever read the text
# found them, and nothing changes until a member approves the list: see Correction::Approval.
#
# old_words are exactly as Edition#texts gives them under the name in place, which for the body of a text is HTML.
# They belong to one version of the text, whose Edition#reading is in reading.
class Correction < ApplicationRecord
  # The first ones change a fact.
  KINDS = %w[name date place price fact language]
  JAPANESE = /[\p{Hiragana}\p{Katakana}\p{Han}]/

  def self.refusal(reason) = ->(*) { I18n.t(reason, scope: "gestio.corrections.refusals", locale: :ca) }

  belongs_to :owner, polymorphic: true
  belongs_to :decided_by, class_name: "Member", optional: true

  enum :state, %w[waiting refused approved].index_by(&:itself), default: "waiting"

  scope :of_text, ->(edition) { where(language: edition.language, reading: edition.reading) }
  scope :decided, -> { where.not(state: "waiting").order(decided_at: :desc, id: :desc) }

  normalizes :old_meaning, :new_meaning, :reason, with: -> { it.squish.presence }

  validates :language, inclusion: Edition::LANGUAGES
  validates :kind, inclusion: KINDS
  validates :old_words, :new_words, :reason, presence: true
  # Who approves reads no Japanese.
  validates :old_meaning, :new_meaning, presence: {message: refusal(:no_meaning)}, if: :japanese?
  validates :old_meaning, :new_meaning, absence: true, unless: :japanese?
  validates :old_meaning, :new_meaning, :reason, format: {without: JAPANESE, message: refusal(:not_in_english)}, allow_nil: true
  validate :fits_in_text, if: -> { waiting? && (new_record? || changes.keys.intersect?(%w[new_words reading state])) }

  # The texts by name, with each of these in the place of what it corrects.
  def self.put_in(texts, corrections)
    corrections.group_by(&:place).reduce(texts) do |all, (place, some)|
      text = all.fetch(place)
      # From the last one, so that the places of the others stay where they are.
      ranges = some.map { [it.range_in(text), it.new_words] }.sort_by { |range, _| -range.begin }
      all.merge place => ranges.each_with_object(text.dup) { |(range, words), changed| changed[range] = words }
    end
  end

  def fact? = kind != "language"
  def japanese? = [old_words, new_words].any? { it.to_s.match? JAPANESE }
  def edition = owner.newest_edition(language)

  # Whether it is about the text as it is now, and nobody is writing there.
  def current? = !!edition&.then { it.reading == reading && !it.being_written? }

  # Whether it is still true of a text that somebody has changed and published since.
  def fits_again? = !current? && !!edition&.live? && dup.tap { it.assign_attributes owner:, reading: edition.reading }.valid?

  def mark = [id, lock_version].join(":")
  def self.id_in(mark) = mark.split(":").first

  def in_words(words) = html? ? Block::Text.spaced(words).text : words

  # One that makes the text shorter counts for nothing, because it can still be refused.
  def growth = [new_words.length - old_words.length, 0].max

  # Nil unless they are there once.
  def range_in(text)
    start = text.to_s.index(old_words)
    start...(start + old_words.size) if start && start == text.rindex(old_words)
  end

  def decide(state, by:) = update!(state:, decided_by: by, decided_at: Time.current)

  # seen is the mark of what the member read. Each of these says false when it was not done.
  def reword(seen:, **words) = while_seen(seen) { waiting? && update(words) }

  # Somebody has looked at the text as it is now, and the words are still wrong.
  def keep(seen:) = while_seen(seen) { waiting? && edition&.live? && update(reading: edition.reading) }

  def refuse(seen:, by:) = while_seen(seen) { waiting? && decide("refused", by:) }

  def take_back(seen:) = while_seen(seen) { refused? && update(state: "waiting", decided_by: nil, decided_at: nil) }

  private

  def html? = place.end_with?("_body")

  def while_seen(seen) = with_lock { (mark == seen && yield) || false }

  def fits_in_text
    return if [old_words, new_words].any?(&:blank?)

    text = edition.texts[place] if edition&.reading == reading
    range = range_in(text) or return refuse_words(:old_words, text.to_s.include?(old_words) ? :repeated : :missing)

    others = owner.corrections.waiting.of_text(edition).where(place:).excluding(self).to_a
    changed = text.dup.tap { it[range] = new_words }
    reason = if others.filter_map { it.range_in text }.any? { it.overlap? range } then :overlaps
    elsif new_words == old_words then :same
    elsif html? && elements(changed) != elements(text) then :not_only_words
    elsif place == "title" && text.length + [self, *others].sum(&:growth) > Edition::LONGEST_TITLE then :too_long
    end
    refuse_words :new_words, reason if reason
  end

  def refuse_words(field, reason) = errors.add(field, reason, message: self.class.refusal(reason))

  # The format and the links, which a correction leaves as they are.
  def elements(html) = Nokogiri::HTML5.fragment(html).css("*").map { [it.name, it.attributes.transform_values(&:value)] }
end
