# The approved expenses of one year: of the grant, or of the Casal.
class Gestio::ExpenseTotalsController < Gestio::BaseController
  def show
    @grant_years = GrantYear.newest_first.to_a
    first = CasalYear.of(Expense.where(state: %w[sent approved]).minimum(:issued_on) || Date.current).year
    @casal_years = CasalYear.of(Date.current).year.downto(first).map { CasalYear.new(it) }
    @year = chosen_year || not_found
    @totals = Expense::Totals.new(@year.expenses)
    @expenses = one_page(@year.expenses.approved.for_list.latest_first, total: @totals.whole.count).to_a
    @warnings = Expense::Warnings.of(@expenses)
  end

  private

  def chosen_year
    if params[:casal]
      @casal_years.find { it.year.to_s == params[:casal] }
    elsif params[:subvencio]
      @grant_years.find { it.starts_on.year.to_s == params[:subvencio] }
    else
      @grant_years.find { Date.current.between?(it.starts_on, it.ends_on) } || @casal_years.first
    end
  end
end
