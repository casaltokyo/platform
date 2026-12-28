class Gestio::BudgetLinesController < Gestio::PiecesController
  private

  def fields = %i[name note price quantity]
end
