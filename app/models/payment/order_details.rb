require "prawn"

# The paper about money that was paid before the activity, as a PDF: whether the order was accepted, what it was, how
# much came and when, and who sells it. The law says what has to be in it. rows are labels with their lines.
class Payment::OrderDetails
  # It has every letter of Catalan and Japanese, and the PDF takes only those that it uses.
  FONT = Rails.root.join("config/fonts/BIZUDPGothic-Regular.ttf").to_s
  QUIET = "595959"

  def initialize(title:, statement:, rows:)
    @title, @statement, @rows = title, statement, rows
  end

  def pdf
    Prawn::Document.new(page_size: "A4", margin: 56, info: {Title: @title}) do |page|
      page.font FONT
      page.text @title, size: 18, leading: 4
      page.move_down 12
      page.text @statement, size: 11, leading: 5
      @rows.each { |label, lines| write_row page, label, lines }
    end.render
  end

  private

  def write_row(page, label, lines)
    page.move_down 14
    page.text label, size: 9, leading: 3, color: QUIET
    lines.each { page.text it, size: 11, leading: 5 }
  end
end
