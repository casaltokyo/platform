# Time that counts only the days on which somebody can be expected to answer: from Monday to Friday, without the
# public holidays of Japan.
module WorkingTime
  # What arrives on another day counts from the beginning of the next working day.
  def self.after(time, days)
    time = time.in_time_zone
    time = time.next_day.beginning_of_day until working_day?(time.to_date)
    days.times { time = next_working_day(time) }
    time
  end

  def self.working_day?(date) = date.on_weekday? && !holiday?(date)

  def self.next_working_day(time)
    time = time.next_day
    time = time.next_day until working_day?(time.to_date)
    time
  end
  private_class_method :next_working_day

  # A message has to come in also when the list of holidays does not have its year yet.
  def self.holiday?(date) = Holiday.known?(date) && Holiday.on(date).present?
  private_class_method :holiday?
end
