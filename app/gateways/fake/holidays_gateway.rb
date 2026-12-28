# Publishes the list that is in the repository, or the days of a test.
class Fake::HolidaysGateway < HolidaysGateway
  include Fake::Recorder

  class_attribute :days

  def self.reset
    super
    self.days = nil
  end

  def published
    record :published
    lines = (days || Holiday::FILE.readlines(chomp: true).drop(1)).map { |line| line.split(",").then { |date, name| "#{Date.iso8601(date).strftime("%Y/%-m/%-d")},#{name}" } }
    ["国民の祝日・休日月日,国民の祝日・休日名称", *lines].join("\r\n").encode("Windows-31J").b + "\r\n".b
  end
end
