class Assistant::ReceiptReading < Assistant::Task
  self.kind = :private
  self.part = :expenses
  self.files = %i[receipt]

  self.structure = Assistant::Structure.new(
    supplier: {type: %w[string null], description: "Name of the shop or company that issued the receipt, as printed, with the branch."},
    registration_number: {type: %w[string null], description: "The issuer's Japanese registration number: T and 13 digits, without spaces or hyphens."},
    number: {type: %w[string null], description: "Number of the receipt or invoice, as printed."},
    date: {type: %w[string null], description: "Date of issue, as YYYY-MM-DD."},
    currency: {type: %w[string null], description: "ISO 4217 code of the amounts, such as JPY or EUR."},
    total: {type: %w[number null], description: "Total paid, tax included."},
    tax: {type: %w[number null], description: "Consumption tax inside the total, all rates added."},
    bought: {type: %w[string null], description: "What was bought, in Catalan, in one line of at most 200 characters."},
    category: {type: %w[string null], enum: [*Expense::CATEGORIES.keys, nil], description: "The kind of expense."},
    several_receipts: {type: "boolean", description: "Whether the document shows more than one receipt or invoice."}
  )
end
