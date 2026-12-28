# Loads what somebody found in the texts that Correction::Batches wrote. The file is YAML and stays outside the
# repository, because it has texts of the Casal:
#
#   - record: Activity/0190a1b2-0000-7000-8000-000000000000
#     read: {ca: "0190a1b2-0000-7000-8000-000000000001-1", ja: "0190a1b2-0000-7000-8000-000000000002-1"}
#     english_title: Chestnut party
#     corrections:
#       - language: ja
#         text: text_0_body
#         old: "会場は例町会館です"
#         new: "会場は見本ホールです"
#         kind: place
#         reason: "The activity is at the Sample Hall, and the Catalan text says so too."
#         old_meaning: "The venue is the Example Town Hall"
#         new_meaning: "The venue is the Sample Hall"
#   - record: Post/0190a1b2-0000-7000-8000-000000000003
#     read: {ca: "0190a1b2-0000-7000-8000-000000000004-1"}
#     corrections: []
#
# record and the values of read are copied from the file of texts, where they are record and reading. A record
# without mistakes is here too: what is in read is not given to anybody again. english_title is for a record whose
# name has Japanese letters. kind is one of Correction::KINDS. old_meaning and new_meaning are there when old or new
# have Japanese letters, and only then. These two, reason and english_title are in English, without Japanese letters.
#
# old is copied letter by letter from the text of that name, and is there only once. In a text whose name ends in
# "_body" it is HTML, and new keeps the same tags and links. The words go between quotes, or YAML takes "18:00" for a
# number.
#
# A text with a finding that does not match is not loaded at all, and problems says which. The others are, and the
# same file can be loaded again once it is corrected: what is here already stays as the member left it.
class Correction::FileLoader
  FIELDS = %w[record read english_title corrections]
  NEEDED = %w[language text old new kind reason]
  FIELDS_OF_CORRECTION = [*NEEDED, "old_meaning", "new_meaning"]

  attr_reader :counts, :problems

  def initialize(path)
    @records = YAML.safe_load_file(path)
    @counts, @problems = {texts: 0, new: 0, here_already: 0, refused_before: 0}, []
    raise ArgumentError, "The file has to be a list of records" unless @records.is_a?(Array) && @records.all?(Hash)

    @records.each.with_index(1) { |record, number| check_form record, number }
  end

  # The problems name a finding by its number, because what is printed can end in a log.
  def load
    owners = TextReading.owners.index_by { "#{it.class.polymorphic_name}/#{it.id}" }
    @records.each.with_index(1) do |record, number|
      owner = owners[record["record"]]
      next problem(number, "there is no such record") unless owner

      title = owner.readable_name || record["english_title"]
      next problem(number, "english_title is missing, or has Japanese letters") if title.nil? || record["english_title"]&.match?(Correction::JAPANESE)

      record["read"].each { |language, reading| read owner, language, reading, record, number }
    end
    self
  end

  private

  def check_form(record, number)
    corrections = record.fetch("corrections")
    fields = [*record.keys - FIELDS, *corrections.flat_map(&:keys) - FIELDS_OF_CORRECTION]
    raise ArgumentError, "Record #{number} has unknown fields: #{fields.uniq.to_sentence(locale: :en)}" if fields.any?
    raise ArgumentError, "Record #{number} has a correction without some of #{NEEDED.to_sentence(locale: :en)}" unless corrections.all? { (NEEDED - it.keys).empty? }
    raise ArgumentError, "Record #{number} has values that are not text: put them between quotes" unless [*record.slice("record", "english_title").values, *record.fetch("read").to_a.flatten, *corrections.flat_map(&:values)].all?(String)
    raise ArgumentError, "Record #{number} has corrections of a language that is not in read" if (corrections.pluck("language") - record["read"].keys).any?
  end

  def problem(number, reason, correction: nil) = @problems << ["Record #{number}", ("correction #{correction}" if correction), reason].compact.join(", ")

  def read(owner, language, reading, record, number)
    return problem(number, "the text in #{language.inspect} is another by now") unless owner.newest_edition(language)&.reading == reading

    owner.transaction do
      # A member's draft can still be thrown away, and then those of the text under it hold again.
      still_here = owner.newest_edition(language).being_written? ? [reading, owner.live_edition(language)&.reading].compact : reading
      owner.corrections.waiting.where(language:).where.not(reading: still_here).destroy_all
      counts, problems = Hash.new(0), @problems.size
      record["corrections"].each.with_index(1) do |finding, place|
        next unless finding["language"] == language

        counts[add(owner, reading, finding) { problem(number, it, correction: place) }] += 1
      end
      raise ActiveRecord::Rollback if @problems.size > problems

      owner.text_readings.find_or_initialize_by(language:).update!(reading:, **record.slice("english_title"))
      counts.each { |what, times| @counts[what] += times }
      @counts[:texts] += 1
    end
  end

  def add(owner, reading, finding)
    correction = Correction.new(owner:, reading:, language: finding["language"], place: finding["text"], old_words: finding["old"], new_words: finding["new"], **finding.slice("kind", "reason", "old_meaning", "new_meaning"))
    same = owner.corrections.where(correction.slice(:language, :place, :old_words))
    return :here_already if same.exists?(reading:)
    return :refused_before if same.refused.exists?(new_words: correction.new_words)

    correction.save ? :new : yield(correction.errors.map { "#{it.attribute}: #{it.message}" }.join("; "))
  end
end
