class Gestio::Contacts::FamiliesController < Gestio::BaseController
  def create
    contact = Contact.find(params[:contact_id])
    contact.with_lock { contact.family || contact.update!(family: Family.new) }
    redirect_to gestio_family_path(contact.family), status: :see_other
  end
end
