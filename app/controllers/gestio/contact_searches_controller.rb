class Gestio::ContactSearchesController < Gestio::BaseController
  # merge_into is the contact that the one to find will be joined to.
  def create
    @query = params.expect(:query)
    @merge_into = Contact.find(params[:merge_into]) if params[:merge_into]
    @contacts = Contact.search(@query) - [@merge_into]
  end
end
