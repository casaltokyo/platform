# Each week. The next year is published in February, so until December a week without it only means another try.
class HolidayRenewalJob < ApplicationJob
  def perform
    GoogleCalendar.ask if HolidayList.renew
  rescue ApplicationGateway::Failure, HolidayList::Unusable => error
    logger.warn "The list of holidays was not renewed: #{error.message}"
  ensure
    needed = (Date.current.month == 12) ? Date.current.next_year : Date.current
    raise ApplicationGateway::Refused.because(:holidays_missing, year: needed.year) unless Holiday.known?(needed)
  end
end
