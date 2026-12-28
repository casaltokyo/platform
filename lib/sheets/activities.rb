# Brings the activities that the board has only in its sheets: the calendar of each year, and the sessions of the
# Patufets. It publishes nothing: each one is only for the board until a member announces it. One that can be an
# activity that is here already waits as a CalendarRow until a member says so.
class Sheets::Activities
  Stopped = Wix::Counted::Stopped

  COVERED = Date.new(2025, 10, 1)..Date.new(2027, 12, 31)
  KINDS = Activity::Kind.names(&:dated?)
  PATUFETS = "Patufets"

  DAY = %r{\A(?<day>\d{1,2})/(?<month>\d{1,2})\s*(?<unsure>\?)?\z}
  HOURS = /\A(\d{1,2}):(\d{2})\s*[-–]\s*(\d{1,2}):(\d{2})\z/

  def initialize(folder:, test_data: false, **)
    @folder, @test_data = folder, test_data
    @counts = Hash.new(0)
  end

  def run
    lines = all_lines
    twice = lines.map(&:outside_id).tally.count { |_, times| times > 1 }
    raise Stopped, "The sheets have #{twice} activities twice on one day" if twice > 0

    covered, others = lines.partition { COVERED.cover? it.starts_at.to_date }
    @counts[:lines_out_other_years] = others.size
    ApplicationRecord.transaction do
      EdgePurge.once_for_everything { bring covered }
      GoogleCalendar.ask
    end
    @counts
  end

  private

  def bring(lines)
    @known = ImportedRecord.where(source: CalendarRow::SOURCE).includes(:record).index_by(&:outside_id)
    @waiting = CalendarRow.all.index_by(&:outside_id)
    let_go_of_missing lines.map(&:outside_id)
    lines.each { bring_line it }
    ActivityPair.look_for
    @counts[:waiting_for_a_member] = CalendarRow.waiting.count + ActivityPair.waiting.count
  end

  def bring_line(line)
    if (known = @known[line.outside_id]) then follow line, known
    elsif (waiting = @waiting[line.outside_id]) then waiting.update! line.attributes.slice(*CalendarRow::READ)
    elsif line.candidates.any? then line.save!
    else
      line.become_activity
      @counts[:activities_new] += 1
    end
  end

  # A line whose day or name was corrected in the sheet is another one. The activity of the old line is then no longer
  # of any, so it is among those that the new one can be. A year without its sheet in the folder says nothing.
  def let_go_of_missing(here)
    years = @folder.calendars.keys.map(&:to_s)
    known, waiting = [@known, @waiting].map { |all| all.except(*here).select { |id, _| id.first(4).in? years }.values }
    waiting.each(&:destroy!)
    known.reject(&:deleted?).each do |row|
      day = I18n.l(row.record.starts_at.to_date, format: :long, locale: :ca)
      row.update! source: CalendarRow::NO_LONGER_THERE, outside_id: "#{row.outside_id} #{row.record_id}", notes: [{reason: :calendar_gone, detail: day}]
      @counts[:activities_gone_from_there] += 1
    end
  end

  def follow(line, known)
    if known.deleted? then @counts[:activities_deleted_here] += 1
    elsif known.settings_digest == line.settings_digest then @counts[:activities_same] += 1
    else
      @counts[:activities_changed_there] += 1
      known.update! settings_digest: line.settings_digest, notes: [{reason: :calendar_changed, detail: line.when_in_words}]
    end
  end

  def all_lines
    sessions = @folder.patufets.map { session it }
    @counts[:lines_of_patufets] = sessions.size
    others = @folder.calendars.flat_map { |year, rows| rows.flat_map { in_calendar it, year } }
    @counts[:lines_of_calendars] = others.size
    # The calendar has the sessions too, without their hours.
    days = sessions.to_set { it.starts_at.to_date }
    sessions + others.reject { it.name.match?(/patufet/i) && days.include?(it.starts_at.to_date) }
  end

  def session(row)
    line row, row.date("date") || row.stop("date"), name: row["name"] || PATUFETS, kind_name: "session", series_name: PATUFETS, cancelled: row.answer("cancelled") || false
  end

  def in_calendar(row, year)
    kind_name = row["kind"].presence_in(KINDS) || row.stop("kind")
    %w[dates cancelled].flat_map do |column|
      row[column].to_s.split(/[,;]/).map(&:strip).compact_blank.filter_map do |text|
        date, unsure = day_in(text, year, row, column)
        date ? line(row, date, name: row["name"] || row.stop("name"), kind_name:, series_name: row["series"], cancelled: column == "cancelled", unsure:) : nil
      end
    end
  end

  # Without a date when the sheet says that nobody knows the day.
  def day_in(text, year, row, column)
    if (parts = text.match(DAY))
      month, day = parts.values_at(:month, :day).map(&:to_i)
      return [Date.valid_date?(year, month, day) ? Date.new(year, month, day) : row.stop(column), parts[:unsure].present?]
    end
    row.stop column unless text.include? "?"
    @counts[:dates_without_a_day] += 1
    nil
  end

  # Without its hours it lasts the whole day, and the board is told while there is still time.
  def line(row, date, unsure: false, **)
    starts_at, ends_at = hours_of(row, date)
    to_come = ends_at.future?
    notes = [({reason: :date_unsure} if unsure && to_come), ({reason: :hours_missing} if row["time"].nil? && to_come)].compact
    CalendarRow.new(starts_at:, ends_at:, test_data: @test_data, **).tap do |line|
      line.notes = notes.map { {**it, detail: line.when_in_words} }.presence
      line.identify(unsure:)
      raise Stopped, "#{row.table.name} has something in line #{row.number} that does not fit: #{line.errors.map(&:attribute).uniq.join(", ")}" if line.invalid?
    end
  end

  def hours_of(row, date)
    return [date.beginning_of_day, date.end_of_day] unless row["time"]

    hours = row["time"].match(HOURS)&.captures&.map(&:to_i)
    row.stop "time" unless hours&.each_slice(2)&.all? { |hour, minute| hour < 24 && minute < 60 }
    starts_at, ends_at = hours.each_slice(2).map { |hour, minute| date.in_time_zone.change(hour:, min: minute) }
    (starts_at < ends_at) ? [starts_at, ends_at] : row.stop("time")
  end
end
