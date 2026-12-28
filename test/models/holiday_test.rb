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
    ["<html>", ""].each { |other| assert_raises(ArgumentError) { Holiday.tidy(other) } }
  end

  test "the job brings a new year, and asks for the calendars to be written again" do
    travel_to Time.zone.parse("2027-02-08 05:00")
    HolidayRenewalJob.perform_now
    assert_empty [*HolidayList.all, *GoogleCalendar.all]

    Fake::HolidaysGateway.days = known + ["2028-01-01,元日", "2028-01-10,成人の日"]
    HolidayRenewalJob.perform_now
    assert_equal ["成人の日", nil], [Date.new(2028, 1, 10), Date.new(2028, 1, 11)].map { Holiday.on(it)&.name }
    assert_equal GoogleCalendar::NAMES, GoogleCalendar.order(name: :desc).pluck(:name)
    assert_equal 1, HolidayList.count
  end

  test "a list that cannot be read, or ends before ours, changes nothing" do
    travel_to Time.zone.parse("2027-02-08 05:00")
    [known.first(5), known.first(1020)].each do |days|
      Fake::HolidaysGateway.days = days
      HolidayRenewalJob.perform_now
    end
    assert_empty HolidayList.all
    assert_empty Incident.all
  end

  test "the board knows of a year that is missing only in December, until it comes" do
    Fake::HolidaysGateway.fail_with ApplicationGateway::Unavailable.new("503")
    travel_to(Time.zone.parse("2027-11-29 05:00")) { HolidayRenewalJob.perform_now }
    assert_empty Incident.all

    travel_to Time.zone.parse("2027-12-06 05:00")
    HolidayRenewalJob.perform_now
    assert_match "2028", Incident.unsolved.sole.reason
    travel_to Time.zone.parse("2028-01-03 05:00")
    HolidayRenewalJob.perform_now
    assert_match "2028", Incident.unsolved.sole.reason

    Fake::HolidaysGateway.fail_with nil
    Fake::HolidaysGateway.days = known + ["2028-01-01,元日"]
    HolidayRenewalJob.perform_now
    assert_empty Incident.unsolved
  end

  test "a deploy with a newer file counts more than the list that was brought before" do
    HolidayList.create! content: Holiday::FILE.read.lines[0..-2].join
    assert_equal Holiday::FILE.read.lines.last.first(10), Holiday.last.date.iso8601
  end

  test "the list comes from the address where the government publishes it" do
    stub_request(:get, Holiday::SOURCE).to_return(body: "text")
    on_the_server { assert_equal "text", HolidaysGateway.current(part: nil).published }
  end

  private

  def known = Holiday::FILE.readlines(chomp: true).drop(1)
end
