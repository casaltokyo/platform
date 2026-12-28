# The year of the Casal's own accounts, which begins in the month of config.x.financial_year_begins_in. It is not the
# year of the grant.
class CasalYear < Data.define(:year)
  # The law says how long accounts have to be kept, from the end of their year, and the privacy policy says it too.
  ACCOUNTS_KEPT = 10.years

  def self.first_month = Rails.configuration.x.financial_year_begins_in
  def self.of(date) = new(year: (date.month < first_month) ? date.year - 1 : date.year)

  # The first day whose accounts still have to be here.
  def self.kept_from = of(ACCOUNTS_KEPT.ago.to_date).starts_on

  def starts_on = Date.new(year, self.class.first_month)
  def ends_on = starts_on.next_year.yesterday
  def name = GrantYear.name_of(year)

  # By the date of the receipt, and only what the Casal paid.
  def expenses = Expense.of_the_casal.where(issued_on: starts_on..ends_on)
end
