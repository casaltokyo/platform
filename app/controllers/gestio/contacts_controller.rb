class Gestio::ContactsController < Gestio::BaseController
  before_action :find_contact, only: %i[show edit update destroy]

  def index
    @contacts = one_page_of(Contact.in_order)
  end

  def show
  end

  def new
    @contact = Contact.new
  end

  def create
    @contact = Contact.new(contact_params)
    save_or_show :new, t(".added")
  end

  def edit
  end

  def update
    @contact.assign_attributes contact_params
    save_or_show :edit, t(".saved")
  rescue ActiveRecord::StaleObjectError
    redirect_to edit_gestio_contact_path(@contact), status: :see_other, alert: t("gestio.contacts.changed_meanwhile")
  end

  def destroy
    @contact.with_lock do
      next redirect_to(gestio_contact_path(@contact), status: :see_other, alert: t(".last_of_family")) if @contact.last_of_family? && !params[:with_family]

      @contact.destroy!
      redirect_to gestio_contacts_path, status: :see_other, notice: t(".deleted")
    end
  end

  private

  def find_contact = @contact = Contact.find(params[:id])

  def contact_params = params.expect(contact: [:email_address, :language, :lock_version, :name, :phone, roles: []])

  def save_or_show(form, notice)
    return render(form, status: :unprocessable_content) unless @contact.save

    redirect_to gestio_contact_path(@contact), status: :see_other, notice:
  end
end
