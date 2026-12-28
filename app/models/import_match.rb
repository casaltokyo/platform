# What a member has to decide after an import: whether a line of the calendar sheet, or an activity that was created
# here, is one of these. A key names the choice in the form.
class ImportMatch < Data.define(:subject, :candidates, :contested)
  KINDS = {"row" => CalendarRow, "pair" => ActivityPair}.freeze

  delegate :name, :starts_at, to: :subject

  class << self
    def waiting
      rows = CalendarRow.waiting.order(:starts_at, :id)
      pairs = ActivityPair.waiting.includes(old: %i[current_editions current_address imported_records], activity: %i[current_editions current_address]).sort_by { [it.activity.starts_at, it.id] }
      all = [*rows, *pairs].map { new(subject: it, candidates: it.candidates, contested: false) }
      times = all.select(&:certain?).flat_map(&:activity_ids).tally
      all.map { |match| match.with(contested: match.activity_ids.any? { times.fetch(it, 0) > 1 }) }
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
        !!subject.keep_apart(by:)
      end
    end

    private

    # Read inside the transaction, so that of two members who press at once the second finds it decided.
    def undecided(key)
      kind, id, activity_id = key.split("/")
      ApplicationRecord.transaction do
        subject = KINDS.fetch(kind).waiting.find_by(id:)
        subject ? yield(subject, activity_id) : false
      end
    end
  end

  def key = [KINDS.key(subject.class), subject.id].join("/")
  def key_of(candidate) = [key, candidate.activity.id].join("/")

  # More than one with the same name on one day is a choice, whichever side has them.
  def certain? = !contested && candidates.one? && candidates.first.certain?

  def activity_ids = [*(subject.activity_id unless in_sheet?), *candidates.map { it.activity.id }]

  def in_sheet? = subject.is_a?(CalendarRow)
end
