class Gestio::DecidedCorrectionsController < Gestio::BaseController
  def show
    decided = Correction.decided
    @corrections = one_page(decided.includes(:decided_by, owner: %i[current_editions text_readings]), total: decided.count)
  end
end
