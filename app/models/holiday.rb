# The public holidays of Japan, from the list that its government publishes each February for the next
# year too. config/holidays.csv is a copy, and bin/rails holidays:renew brings a newer one.
class Holiday < Data.define(:date, :name)
  FILE = Rails.root.join("config/holidays.csv")
  SOURCE = "https://www8.cao.go.jp/chosei/shukujitsu/syukujitsu.csv"

  class UnknownYear < StandardError
  end

  class << self
    # Nil on any other day. A year that the list does not have yet is an error: no holiday and not known
    # are two different things.
    def on(date) = known?(date) ? all[date] : raise(UnknownYear, "config/holidays.csv ends in #{last_year}, and #{date} was asked for: bin/rails holidays:renew")

    def between(first, last) = (first..last).filter_map { on it }

    # All that the list has from that day on.
    def from(date) = all.values.select { it.date >= date }

    def known?(date) = date.year.in?(first_year..last_year)

    # The text of the published file, which is in the encoding of Windows, as this one keeps it.
    def tidy(published)
      heading, *days = published.dup.force_encoding("Windows-31J").encode("UTF-8", universal_newline: true).lines(chomp: true)
      raise ArgumentError, "This is not the list of holidays" unless heading.start_with?("国民の祝日") && days.size > 1000

      ["date,name", *days.map { |day| day.split(",").then { |date, name| "#{Date.strptime(date, "%Y/%m/%d").iso8601},#{name}" } }].join("\n") + "\n"
    end

    private

    def all
      @_all ||= FILE.readlines(chomp: true).drop(1).to_h do |line|
        date, name = line.split(",")
        date = Date.iso8601(date)
        [date, new(date:, name:)]
      end
    end

    def first_year = all.keys.first.year
    def last_year = all.keys.last.year
  end
end
