class Gestio::RegisteredAddressesController < Gestio::BaseController
  before_action { @address = RegisteredAddress.current || RegisteredAddress.new }

  def show
  end

  def create
    @address.persisted? ? update : respond(@address.update(address_params))
  end

  def update
    respond @address.save_settings(address_params, read: params[:settings_read], by: Current.member)
  end

  private

  def address_params = params.expect(registered_address: %i[in_japanese in_latin_letters])

  def respond(saved)
    return render(:show, status: :unprocessable_content) unless saved

    redirect_to gestio_registered_address_path, status: :see_other, notice: t("gestio.registered_addresses.saved")
  end
end
