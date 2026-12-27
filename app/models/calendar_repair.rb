# What the check of one night put right in a calendar of Google. repaired is a list of
# {"title", "how"}, where how is added, changed or removed.
class CalendarRepair < ApplicationRecord
  belongs_to :google_calendar

  after_create { BoardNotice.create! kind: "calendar_repair", subject: self }
end
