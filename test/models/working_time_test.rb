require "test_helper"

class WorkingTimeTest < ActiveSupport::TestCase
  test "three working days leave out the weekend and the holidays of Japan" do
    {
      "2027-01-19 10:00" => "2027-01-22 10:00", # Tuesday to Friday
      "2027-01-15 10:00" => "2027-01-20 10:00", # Friday, over a weekend
      "2027-01-08 10:00" => "2027-01-14 10:00", # Friday, over a weekend and the holiday of the 11th
      "2027-01-16 10:00" => "2027-01-21 00:00", # Saturday counts from Monday
      "2027-01-11 10:00" => "2027-01-15 00:00"  # and a holiday from the day after
    }.each { |from, to| assert_equal Time.zone.parse(to), WorkingTime.after(Time.zone.parse(from), 3), from }
  end

  test "a year whose holidays are not known yet counts its weekends" do
    assert_not Holiday.known?(Date.new(2126, 1, 1))
    # The first of January of 2126 is a Tuesday.
    assert_equal Time.zone.parse("2126-01-04 10:00"), WorkingTime.after(Time.zone.parse("2126-01-01 10:00"), 3)
  end
end
