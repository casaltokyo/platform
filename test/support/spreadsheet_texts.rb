require "zip"

# What a file for a spreadsheet says, row by row.
module SpreadsheetTexts
  private

  def rows_of(file)
    zip = Zip::File.open_buffer(StringIO.new(file))
    texts = Nokogiri::XML(zip.read("xl/sharedStrings.xml")).remove_namespaces!.css("si").map(&:text)
    Nokogiri::XML(zip.read("xl/worksheets/sheet1.xml")).remove_namespaces!.css("row").map do |row|
      row.css("c").map { |cell| cell.at("v")&.text&.then { (cell["t"] == "s") ? texts[it.to_i] : it.to_i } }
    end
  end
end
