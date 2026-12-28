class Gestio::ShoppingItemsController < Gestio::PiecesController
  private

  def fields = %i[name note people quantity unit]
end
