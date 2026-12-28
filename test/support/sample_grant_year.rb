require "support/sample_expenses"

# The invented year 2026-27, at 160.5 yen per euro. By hand, each row divided and rounded on its own:
#
#   L1   1,100 -> 6.85
#   L2  10,000 -> 62.31, 3,333 -> 20.77, 20,000 of 25,000 -> 124.61 (15,000 to the grant -> 93.46)
#   L3   8,000 -> 49.84
#   L4   5,000 -> 31.15
module SampleGrantYear
  include SampleExpenses

  private

  def fill_in_year
    Expense.delete_all
    @year = grant_years(:year_2026)
    @year.update! rate: "160.5", rate_option: "b) Mitjana període", to_justify_l1: 100, granted_l1: 40, to_justify_l2: 300, granted_l2: 150, to_justify_l3: 60, granted_l3: 48
    @party = activity_on(Date.new(2026, 11, 14), "Castanyada de prova")
    row "running", 1_100, budget_line: "Material d'oficina"
    @paper = row(@party.id, 10_000, budget_line: "Tallers", number: "R-1", tax: 909)
    @glue = row(@party.id, 3_333, budget_line: "tallers", number: "R-2")
    @hall = row(@party.id, 25_000, budget_line: "Sala", number: "R-3", charged_to_activity: 20_000, charged_to_grant: 15_000)
    row "adult_classes", 8_000, budget_line: "Classes"
    row "running", 5_000, grant_line: "L4", budget_line: "Projector"
  end

  def row(activity_choice, total, **)
    approved(activity_choice:, total:, issued_on: Date.new(2026, 11, 10), official_type: "SUBMINISTRAMENT", paid_on: Date.new(2026, 11, 12), tax_id: "T1234567890123", **)
  end

  def report = GrantReport.new(@year)
end
