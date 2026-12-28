require "axlsx"

# A file for Excel and Google Sheets with one sheet. What people wrote is always a text, so a name that begins with "="
# is no formula.
module SpreadsheetFile
  TYPE = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"

  # Whole numbers stay numbers, and everything else is a text.
  def self.write(name:, header:, rows:)
    package = Axlsx::Package.new
    package.use_shared_strings = true
    package.workbook.add_worksheet(name:, escape_formulas: true) do |sheet|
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
end
