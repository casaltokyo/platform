class Gestio::Contacts::MergesController < Gestio::BaseController
  before_action -> { @contact = Contact.find(params[:contact_id]) }
  before_action -> { @other = Contact.where.not(id: @contact).find(params[:other]) }, if: -> { params[:other] || action_name == "create" }

  # First which one, and then whether that is right.
  def new
    @look_alikes = @contact.look_alikes unless @other
  end

  def create
    Contact::Merge.new(@contact, @other).call
    redirect_to gestio_contact_path(@contact), status: :see_other, notice: t(".done")
  end
end
