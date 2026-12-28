# days_before counts back from the day of an activity, and after it is less than 0. A form asks for a number of
# days and for one side of that day.
module CountedDays
  extend ActiveSupport::Concern

  # Of one year to the next, with room.
  MOST = 800

  included do
    validates :days_before, numericality: {only_integer: true, in: -MOST..MOST}, allow_nil: true
  end

  def days = days_before&.abs
  def side = days_before.to_i.negative? ? "after" : "before"
end
