class Gestio::ContactSearchesController < Gestio::BaseController
  def create
    @query = params.expect(:query)
    @merge_into = Contact.find(params[:merge_into]) if params[:merge_into]
    @contacts = Contact.search(@query) - [@merge_into]
  end
end
