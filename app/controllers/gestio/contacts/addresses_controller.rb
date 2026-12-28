class Gestio::Contacts::AddressesController < Gestio::BaseController
  before_action -> { @contact = Contact.find(params[:contact_id]) }

  def create
    if @contact.add_address(params.expect(:email_address))
      @contact.keep_for_good
      redirect_to gestio_contact_path(@contact), status: :see_other, notice: t(".added")
    else
      redirect_to gestio_contact_path(@contact), status: :see_other, alert: t(@contact.errors.first.type, scope: "gestio.contacts.addresses.create")
    end
  end

  def destroy
    removed = @contact.remove_address(params[:id])
    redirect_to gestio_contact_path(@contact), status: :see_other, notice: (t(".removed") if removed)
  end
end
