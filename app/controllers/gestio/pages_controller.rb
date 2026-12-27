class Gestio::PagesController < Gestio::RecordsController
  private

  def model = Page
  def in_order = Page.left_joins(:current_address).order("addresses.path")
end
