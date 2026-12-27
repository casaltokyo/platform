# What the assistant read in a receipt, as fields of the expense.
class Expense::Reading
  def initialize(answer) = @answer = answer

  def fields
    {supplier: text("supplier"), tax_id: text("registration_number"), number: text("number"), issued_on:, total: (amount("total") unless foreign?), tax: (amount("tax") unless foreign?),
     currency: (currency if foreign?), foreign_total: (@answer["total"]&.to_d if foreign?), description: text("bought"), category: @answer["category"], several_receipts: (true if several_receipts?)}.compact
  end

  def several_receipts? = @answer["several_receipts"]

  def foreign? = currency != "JPY" && @answer["total"].present?

  # In yen, and nil when the receipt has another currency.
  def total = fields[:total]

  private

  def currency = @answer["currency"].to_s.upcase[/\A[A-Z]{3}\z/] || "JPY"
  def text(name) = @answer[name]&.squish&.first(Expense::LONGEST_TEXT).presence
  def amount(name) = @answer[name]&.round&.then { it if it.positive? }

  def issued_on
    Date.iso8601(@answer["date"].to_s)
  rescue Date::Error
    nil
  end
end
