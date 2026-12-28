# What waits for the approval, by the record that it is about. In each one what changes a fact comes first, and
# so do the records that have some.
class Correction::List
  Group = Data.define(:owner, :corrections) do
    def title = owner.readable_name
    def facts? = corrections.any?(&:fact?)
  end

  def initialize
    @current, @outdated = Correction.waiting.includes(owner: %i[current_editions text_readings]).order(:id).partition(&:current?)
  end

  def groups = @_groups ||= group(@current)

  # Their text was changed after somebody read it, or a member is writing there.
  def left_out = @_left_out ||= group(@outdated)

  # Drafts of an import that go out with the approval, with corrections or without any.
  def new_texts
    @_new_texts ||= TextReading.where(owner_id: Edition.draft.where(saved_by_id: nil).select(:owner_id)).includes(owner: %i[current_editions text_readings]).select(&:to_publish?).map(&:edition).sort_by { it.owner.readable_name.to_s }
  end

  def empty? = groups.empty? && left_out.empty? && new_texts.empty?

  private

  def group(corrections)
    corrections.group_by(&:owner).map { |owner, some| Group.new(owner:, corrections: some.sort_by { [Correction::KINDS.index(it.kind), it.language, it.id] }) }
      .sort_by { [it.facts? ? 0 : 1, it.title.to_s] }
  end
end
