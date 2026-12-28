class Gestio::ManualTasksController < Gestio::PiecesController
  private

  def fields = %i[days details name responsible_id role second_responsible_id side]
  def piece_params = with_days_before(super)
end
