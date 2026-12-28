require "axlsx"

# The guest list as a file for Excel and Google Sheets: a row for each person, and one for a booking of products alone.
# What people wrote is always a text, so a name that begins with "=" is no formula.
class GuestList::Spreadsheet
  TYPE = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"

  delegate :band_name, :booking_name, :payment_of_guest, :photos_in_words, :pieces_in_words, :t, to: "ApplicationController.helpers", private: true

  def initialize(list, allergies:)
    @list = list
    @allergies = allergies
  end

  # What belongs to the whole booking is only in its first row, so that a sum of the column is right.
  def rows
    @list.bookings.flat_map do |booking|
      people = @list.people_of(booking).presence || [nil]
      once = of_booking(booking)
      people.each_with_index.map { |person, index| of_person(booking, person) + (index.zero? ? once : [nil] * once.size) }
    end
  end

  def header
    names = [:booking, :name, :band, :age, *(:allergies if @allergies), :photos, :email_address, :phone, :language, :products, :total, :payment, :code, :added_by]
    names.map { t(it, scope: "gestio.guests.columns") }
  end

  def to_s
    package = Axlsx::Package.new
    package.use_shared_strings = true
    package.workbook.add_worksheet(name: t("gestio.guests.sheet"), escape_formulas: true) do |sheet|
      sheet.add_row header, style: sheet.styles.add_style(b: true), types: :string
      rows.each { |row| sheet.add_row row, types: row.map { it.is_a?(Integer) ? :integer : :string } }
      sheet.sheet_view.pane do |pane|
        pane.state = :frozen
        pane.top_left_cell = "A2"
        pane.y_split = 1
        pane.active_pane = :bottom_left
      end
    end
    package.to_stream.string
  end

  private

  def of_person(booking, person)
    return [booking_name(booking), *[nil] * (@allergies ? 5 : 4)] unless person

    [booking_name(booking), person.name, band_name(person.category), person.age, *([person.allergies_now] if @allergies), photos_in_words(@list, person)]
  end

  def of_booking(booking)
    [booking.email_address, booking.phone, t(booking.language, scope: "public.languages"), pieces_in_words(@list.products_of(booking)).join(", ").presence,
      booking.total, payment_of_guest(booking), booking.ticket_code&.code, booking.added_by&.name]
  end
end
