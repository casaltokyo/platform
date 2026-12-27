# What waits for the approval, by the record that it is about. In each one what changes a fact comes first, and
# so do the records that have some.
class Correction::List
  Group = Data.define(:owner, :corrections) do
    def title = Correction::List.title_of(owner)
    def facts? = corrections.any?(&:fact?)
  end

  # Nil for one in Japanese whose name nobody has put in English.
  def self.title_of(owner)
    [owner.name, *owner.text_readings.map(&:english_title)].compact.find { !it.match? Correction::JAPANESE }
  end

  def initialize
    @current, @left_out = Correction.waiting.includes(owner: %i[current_editions text_readings]).order(:id).partition(&:current?)
  end

  def groups = @_groups ||= group(@current)

  # Their text was changed after somebody read it, or a member is writing there.
  def left_out = @_left_out ||= group(@left_out)

  # Drafts of an import that go out with the approval, with corrections or without any.
  def new_texts
    @_new_texts ||= TextReading.includes(owner: %i[current_editions text_readings]).select(&:to_publish?).map(&:edition).sort_by { self.class.title_of(it.owner).to_s }
  end

  def empty? = groups.empty? && left_out.empty? && new_texts.empty?

  private

  def group(corrections)
    corrections.group_by(&:owner).map { |owner, some| Group.new(owner:, corrections: some.sort_by { [Correction::KINDS.index(it.kind), it.language, it.id] }) }
      .sort_by { [it.facts? ? 0 : 1, it.title.to_s] }
  end
end
