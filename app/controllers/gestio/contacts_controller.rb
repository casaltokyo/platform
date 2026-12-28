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
    save_or_show :new, @contact.save, t(".added")
  end

  def edit
  end

  def update
    saved = @contact.save_settings(contact_params, read: params[:settings_read], by: Current.member)
    @contact.keep_for_good if saved
    save_or_show :edit, saved, t(".saved")
  end

  def destroy
    @contact.with_lock do
      next redirect_to(gestio_contact_path(@contact), status: :see_other, alert: t(".last_of_family")) if @contact.last_of_family? && !params[:with_family]

      next redirect_to(gestio_contact_path(@contact), status: :see_other, alert: @contact.errors[:base].first) unless @contact.destroy

      redirect_to gestio_contacts_path, status: :see_other, notice: t(".deleted")
    end
  end

  private

  def find_contact = @contact = Contact.find(params[:id])

  def contact_params = params.expect(contact: [:email_address, :language, :name, :phone, roles: []])

  def save_or_show(form, saved, notice)
    return render(form, status: :unprocessable_content) unless saved

    redirect_to gestio_contact_path(@contact), status: :see_other, notice:
  end
end
