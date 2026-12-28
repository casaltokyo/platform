# The receipts of a line as text for the official sheet: a row for each, with tabs between the cells. Its columns I to
# O are formulas, so there are two blocks, and each is pasted on its own.
#
# A sheet reads what is pasted as if somebody typed it. A text that it would take for a formula, a date or a number
# begins with an apostrophe, which says that it is a text. So does one with a quotation mark in front: the sheet would
# take it for the beginning of a cell that goes on until the next one, over tabs and lines.
class GrantReport::PasteRows
  KIND_OF_COST = "DIRECTA"
  CURRENCY = "JPY"

  # In Catalan, Spanish and English, whole or cut short.
  MONTH = /(?:gen(?:er)?|ene(?:ro)?|jan(?:uary)?|feb(?:rer|rero|ruary)?|mar(?:ç|zo|ch)?|abr(?:il)?|apr(?:il)?|maig|mayo?|jun(?:y|io|e)?|jul(?:iol|io|y)?|ago?(?:st|sto)?|aug(?:ust)?|set(?:embre)?|sept?(?:iembre|ember)?|oct(?:ubre|ober)?|nov(?:embre|iembre|ember)?|des(?:embre)?|dic(?:iembre)?|dec(?:ember)?)\.?/i
  # What a sheet would change: a formula, a number with a zero in front, too many digits or in brackets, one with an
  # exponent, an hour, and what looks like a day or a month.
  READ_AS_SOMETHING_ELSE = /\A(?:["'=+\-@＝＋－＠]|\(\d|0\d+\z|\d{12,}\z|\d+[.,]?\d*e[+\-]?\d+\z|\d{1,2}:\d{2}|\d{1,4}[-\/.]\d{1,4}(?:[-\/.]\d{1,4})?\z|\d{1,2}[-\/. ]*(?:de |d')?#{MONTH}(?:[-\/. ]*(?:del? )?\d{1,4})?\z|#{MONTH}[-\/. ]*(?:del? )?\d{1,4}\z)/i

  # What a cell needs and the expense lacks. Each is a field of the form of the expense.
  NEEDED = {official_type: :no_type, paid_on: :no_paid_on, tax_id: :no_tax_id, budget_line: :no_concept}

  BLOCKS = {"A-H" => :first_cells, "P-Z" => :last_cells}

  def initialize(expenses, grant_year:)
    @expenses = expenses
    @grant_year = grant_year
  end

  # By the columns where each one goes.
  def blocks = BLOCKS.transform_values { |cells| @expenses.each_with_index.map { |expense, index| send(cells, expense, first: index.zero?).join("\t") }.join("\n") }

  # What a member has to look at before pasting. The rows are complete without it, so the totals do not change.
  def lacking = @_lacking ||= @expenses.index_with { lacking_in it }.reject { |_, lacks| lacks.empty? }

  private

  def lacking_in(expense)
    [*NEEDED.filter_map { |field, lack| lack if expense[field].blank? }, *(:note_cut if tidy(expense.note_with_activity).length > Expense::LONGEST_NOTE)]
  end

  def first_cells(expense, **)
    [KIND_OF_COST, text(expense.official_type), text(expense.number || ["S/N", expense.tax_id].compact.join(" ")), day(expense.issued_on), day(expense.paid_on),
      text(expense.supplier), text(expense.tax_id), text(expense.description)]
  end

  # The sheet asks for the currency and its rate once, in the first row.
  def last_cells(expense, first:)
    [text(expense.note_with_activity, longest: Expense::LONGEST_NOTE), text(expense.budget_line), *(first ? [CURRENCY, text(@grant_year.rate_option), decimal(@grant_year.rate)] : [nil] * 3),
      expense.total, expense.tax, expense.cost_to_activity, expense.cost_to_grant, expense.charged_to_other_grant, text(expense.other_grant)]
  end

  def day(date) = date && I18n.l(date, format: "%d/%m/%Y", locale: :ca)
  def decimal(number) = number.to_s("F").delete_suffix(".0").tr(".", ",")

  def text(value, longest: Expense::LONGEST_TEXT)
    tidy(value).truncate(longest).then { it.match?(READ_AS_SOMETHING_ELSE) ? "'#{it}" : it }
  end

  # In one line, without what nobody sees, and each accent in one piece with its letter, as in the lists of the sheet.
  def tidy(value) = value.to_s.unicode_normalize(:nfc).gsub(/[[:space:][:cntrl:]\p{Cf}]+/, " ").strip
end
