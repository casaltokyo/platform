class Gestio::Contacts::SubscriptionsController < Gestio::BaseController
  def destroy
    contact = Contact.find(params[:contact_id])
    contact.leave_newsletter because: :board
    redirect_to gestio_contact_path(contact, anchor: "newsletter"), status: :see_other, notice: t(".done")
  end
end
