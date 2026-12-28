class Gestio::PackOffersController < Gestio::BaseController
  before_action -> { @pack_offer = PackOffer.find(params[:id]) }, only: %i[edit update destroy]

  def index
    @pack_offers = PackOffer.in_order
  end

  def new
    @pack_offer = PackOffer.new
  end

  def create
    @pack_offer = PackOffer.new(pack_offer_params)
    save_or_show :new, @pack_offer.save
  end

  def edit
  end

  def update
    save_or_show :edit, @pack_offer.save_settings(pack_offer_params, read: params[:settings_read], by: Current.member)
  end

  def destroy
    @pack_offer.destroy!
    redirect_to gestio_pack_offers_path, status: :see_other, notice: t(".deleted", name: @pack_offer.name_ca)
  end

  private

  def pack_offer_params = params.expect(pack_offer: %i[lesson_count name_ca name_ja on_sale price weeks])

  def save_or_show(form, saved)
    return render(form, status: :unprocessable_content) unless saved

    redirect_to gestio_pack_offers_path, status: :see_other, notice: t("gestio.pack_offers.saved", name: @pack_offer.name_ca)
  end
end
