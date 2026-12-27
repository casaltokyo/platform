# The newest list of public holidays that the platform brought by itself. There is at most one.
class HolidayList < ApplicationRecord
  Unusable = Class.new(StandardError)

  class << self
    # Says whether something is different now.
    def renew
      content = Holiday.tidy(HolidaysGateway.current(part: nil).published)
      raise Unusable, "The list of holidays ends before the one that is here" if content.lines.last < Holiday.last.date.iso8601
      return false if content == Holiday.list

      (first || new).update!(content:)
      true
    rescue ArgumentError, EncodingError => error
      raise Unusable, error.message
    end
  end
end
