# What a member has to decide after an import: whether a line of the calendar sheet, or an activity that was created
# here, is one of these. A key names the choice in the form.
class ImportMatch < Data.define(:subject, :candidates)
  KINDS = {"row" => CalendarRow, "pair" => ActivityPair}.freeze
  UNDECIDED = {"row" => -> { CalendarRow.all }, "pair" => -> { ActivityPair.waiting }}.freeze

  class << self
    def waiting
      rows = CalendarRow.order(:starts_at, :id)
      pairs = ActivityPair.waiting.includes(old: %i[current_editions current_address imported_records], activity: %i[current_editions current_address]).sort_by { [it.activity.starts_at, it.id] }
      [*rows, *pairs].map { new(subject: it, candidates: it.candidates) }
    end

    # Says whether it was done: somebody else can have decided meanwhile.
    def join(key)
      undecided key do |subject, activity_id|
        next subject.join if subject.is_a? ActivityPair

        activity = Activity.find_by(id: activity_id)
        !!activity && subject.join(activity)
      end
    end

    def keep_apart(key, by:)
      undecided key do |subject, _|
        subject.is_a?(ActivityPair) ? subject.keep_apart(by:) : !!subject.become_activity
      end
    end

    private

    # Read inside the transaction, so that of two members who press at once the second finds it decided.
    def undecided(key)
      kind, id, activity_id = key.split("/")
      ApplicationRecord.transaction do
        subject = UNDECIDED.fetch(kind).call.find_by(id:)
        subject ? yield(subject, activity_id) : false
      end
    end
  end

  def key = [KINDS.key(subject.class), subject.id].join("/")
  def key_of(candidate) = [key, candidate.activity.id].join("/")

  # More than one with the same name on one day is a choice.
  def certain? = candidates.one? && candidates.first.certain?

  def in_sheet? = subject.is_a?(CalendarRow)
  def name = in_sheet? ? subject.name : subject.activity.name
  def starts_at = in_sheet? ? subject.starts_at : subject.activity.starts_at
end
