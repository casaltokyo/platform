class Gestio::MailTextsController < Gestio::PiecesController
  private

  def fields = %i[body_ca body_ja days name side]
  def piece_params = with_days_before(super)
end
