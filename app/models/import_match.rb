# What a member has to decide after an import: whether a line of the calendar sheet, or an activity that was created
# here, is one of these. A key names the choice in the form.
class ImportMatch < Data.define(:subject, :candidates)
  KINDS = {"row" => CalendarRow, "pair" => ActivityPair}.freeze

  class << self
    def waiting
      rows = CalendarRow.order(:starts_at, :id)
      pairs = ActivityPair.waiting.includes(old: %i[current_editions current_address imported_records], activity: %i[current_editions current_address]).sort_by { [it.activity.starts_at, it.id] }
      [*rows, *pairs].map { new(subject: it, candidates: it.candidates) }
    end

    # Says whether it was done: somebody else can have decided meanwhile.
    def join(key)
      kind, id, activity_id = key.split("/")
      subject = KINDS.fetch(kind).find_by(id:) or return false
      return subject.join if subject.is_a? ActivityPair

      activity = Activity.find_by(id: activity_id)
      !!activity && subject.join(activity)
    end

    def keep_apart(key, by:)
      kind, id = key.split("/")
      case KINDS.fetch(kind).find_by(id:)
      in nil then false
      in CalendarRow => row then !!row.with_lock { row.become_activity }
      in ActivityPair => pair then pair.keep_apart(by:)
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
