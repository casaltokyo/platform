class Gestio::Contacts::FamiliesController < Gestio::BaseController
  def create
    contact = Contact.find(params[:contact_id])
    contact.with_lock { contact.update! family: Family.new } unless contact.family
    redirect_to gestio_family_path(contact.family), status: :see_other
  end
end
