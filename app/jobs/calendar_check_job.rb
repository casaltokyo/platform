class CalendarCheckJob < ApplicationJob
  def perform = GoogleCalendar.check
end
