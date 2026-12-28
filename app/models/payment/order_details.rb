require "prawn"

# The paper about money that was paid before the activity, as a PDF: whether the order was accepted, what it was, how
# much came and when, and who sells it. The law says what has to be in it. rows are labels with their lines.
class Payment::OrderDetails
  # It has the letters of Catalan and Japanese, and the PDF takes only those that it uses. An emoji, a letter of Korean
  # or a rare form of a Japanese name would be an empty box, so they are left out.
  FONT = Rails.root.join("config/fonts/BIZUDPGothic-Regular.ttf").to_s
  QUIET = "595959"

  class << self
    # Whether nothing of it would be left out.
    def prints?(text) = text == printed(text)

    def printed(text) = text.each_char.select { letters[it.ord].positive? }.join

    private

    def letters = @_letters ||= TTFunk::File.open(FONT).cmap.unicode.first
  end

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
    lines.each { page.text self.class.printed(it), size: 11, leading: 5 }
  end
end
