class Gestio::SuppliersController < Gestio::PiecesController
  private

  def fields = %i[email_address link name note phone supplies]
end
