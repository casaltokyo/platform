class Gestio::LegalTextsController < Gestio::BaseController
  def index
    @pages, @sentences = LegalText.in_order.partition(&:has_page?)
  end
end
