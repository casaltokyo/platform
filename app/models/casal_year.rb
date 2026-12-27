# The year of the Casal's own accounts, from 1 April to 31 March. It is not the year of the grant.
class CasalYear < Data.define(:year)
  FIRST_MONTH = 4

  def self.of(date) = new(year: (date.month < FIRST_MONTH) ? date.year - 1 : date.year)

  def starts_on = Date.new(year, FIRST_MONTH)
  def ends_on = starts_on.next_year.yesterday
  def name = GrantYear.name_of(year)

  # By the date of the receipt, and only what the Casal paid.
  def expenses = Expense.of_the_casal.where(issued_on: starts_on..ends_on)
end
