require_relative "private_lists"

# Invented sheets of the board, as somebody saves them.
module InventedSheets
  include PrivateLists

  private

  CALENDAR = %w[name dates kind series cancelled time]
  SESSIONS = %w[date time cancelled name]

  def calendar(year, *lines) = {"calendar/#{year}.tsv" => table(CALENDAR, *lines)}
  def sessions(*lines) = {"patufets.tsv" => table(SESSIONS, *lines)}

  def import_activities(files)
    in_folder(files) { Sheets::Activities.new(folder: it).run }
  end

  def in_calendar(id) = ImportedRecord.find_by!(source: "calendar", outside_id: id)
end
