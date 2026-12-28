# A sheet that somebody saved as text with tabs, which is how Google's sheets do it without losing a comma or a line.
# Its first line names the columns, and the order does not matter. An error names the line and never what it says.
class Wix::Table
  Stopped = Wix::Counted::Stopped

  attr_reader :name, :rows

  # columns are those that must be there. Any other one that is there can be read too.
  def initialize(file, columns:)
    @name = file.basename.to_s
    text = file.read(encoding: "bom|utf-8")
    stop "is not saved as UTF-8" unless text.valid_encoding?

    heading, *lines = text.lines(chomp: true).map { |line| line.split("\t", -1).map(&:strip) }
    missing = columns - heading.to_a
    stop "has no column #{missing.join(", ")}" if missing.any?

    @rows = lines.each.with_index(2).filter_map { |cells, number| Row.new(table: self, number:, cells: heading.zip(cells).to_h.transform_values(&:presence)) if cells.any?(&:present?) }
  end

  def stop(what) = raise(Stopped, "#{@name} #{what}", cause: nil)

  class Row < Data.define(:table, :number, :cells)
    DATE = /\A(?:(?<year>\d{4})[-\/](?<month>\d{1,2})[-\/](?<day>\d{1,2})|(?<day>\d{1,2})\/(?<month>\d{1,2})\/(?<year>\d{4}))/

    def [](column) = cells[column]

    # With the day before the month, unless the year comes first.
    def date(column)
      return unless (text = self[column])
      parts = text.match(DATE) or stop(column)
      Date.valid_date?(*parts.values_at(:year, :month, :day).map(&:to_i)) ? Date.new(*parts.values_at(:year, :month, :day).map(&:to_i)) : stop(column)
    end

    # In yen, as "1.500", "1,500 ¥" or "¥1500".
    def yen(column)
      return unless (text = self[column])
      amount = text.unicode_normalize(:nfkc).delete("¥円 ")
      amount.match?(/\A\d{1,3}([.,]\d{3})+\z|\A\d+\z/) ? amount.delete(".,").to_i : stop(column)
    end

    def answer(column)
      case self[column]
      when nil then nil
      when /\A(s[ií]|yes|はい)(?!\p{L})/i then true
      when /\A(no|いいえ)(?!\p{Latin})/i then false
      else stop column
      end
    end

    def stop(column) = table.stop("has something in line #{number}, column #{column}, that cannot be read")
  end
end
