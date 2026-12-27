require "test_helper"

class HolidayTest < ActiveSupport::TestCase
  test "a holiday has its name, and any other day has none" do
    assert_equal "元日", Holiday.on(Date.new(2027, 1, 1)).name
    assert_nil Holiday.on(Date.new(2027, 1, 2))
    assert_equal ["2027-05-03", "2027-05-04", "2027-05-05"], Holiday.between(Date.new(2027, 5, 1), Date.new(2027, 5, 31)).map { it.date.iso8601 }
  end

  test "a day off in place of a holiday that falls on a Sunday counts too" do
    assert Holiday.on(Date.new(2027, 3, 22))
  end

  test "a year that is not published yet is not a year without holidays" do
    assert_not Holiday.known?(Date.new(2200, 1, 1))
    assert_raises(Holiday::UnknownYear) { Holiday.on(Date.new(2200, 1, 1)) }
  end

  test "the published file, in the encoding of Windows, becomes the one that is kept" do
    kept = Holiday::FILE.readlines(chomp: true).drop(1)
    published = ["国民の祝日・休日月日,国民の祝日・休日名称", *kept.map { |line| line.split(",").then { |date, name| "#{Date.iso8601(date).strftime("%Y/%-m/%-d")},#{name}" } }].join("\r\n") + "\r\n"

    assert_equal Holiday::FILE.read, Holiday.tidy(published.encode("Windows-31J").b)
    assert_raises(ArgumentError) { Holiday.tidy("<html>") }
  end
end
