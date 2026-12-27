class Gestio::CalendarsController < Gestio::BaseController
  REPAIRS = 10

  def index
    @calendars = GoogleCalendar.order(name: :desc)
    @repairs = CalendarRepair.includes(:google_calendar).order(created_at: :desc).limit(REPAIRS)
  end
end
