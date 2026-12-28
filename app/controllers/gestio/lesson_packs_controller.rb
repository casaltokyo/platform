class Gestio::LessonPacksController < Gestio::BaseController
  before_action -> { @pack = LessonPack.find(params[:id]) }, only: %i[show update]

  def index
    packs = LessonPack.includes({contact: :identity}, :teacher, :lessons)
    @going_on = packs.going_on.order(:expires_on, :id)
    @offered = packs.to_be_paid.newest_first
    @over = one_page(packs.over.newest_first, total: LessonPack.over.count)
  end

  def new
    contact = Contact.find_by(id: params[:contact_id])
    @pack = LessonPack.new(contact:, language: contact&.language || "ca")
  end

  def create
    offer = PackOffer.on_sale.find_by(id: chosen[:pack_offer_id])
    @pack = offer ? LessonPack.of(offer, **typed) : LessonPack.new(typed)
    return redirect_to(gestio_lesson_pack_path(@pack), status: :see_other, notice: t(".made")) if @pack.save

    @pack.errors.add :base, :offer_gone, message: LessonPack.refusal(:offer_gone) unless offer
    render :new, status: :unprocessable_content
  end

  def show
  end

  def update
    if @pack.save_settings(params.expect(lesson_pack: LessonPack.settings), read: params[:settings_read], by: Current.member)
      redirect_to gestio_lesson_pack_path(@pack), status: :see_other, notice: t(".saved")
    else
      render :show, status: :unprocessable_content
    end
  end

  private

  def chosen = params.expect(lesson_pack: %i[contact_id expires_on language pack_offer_id teacher_id])

  # Without a day, it is the one that the pack has by default.
  def typed = chosen.except(:pack_offer_id).to_h.symbolize_keys.compact_blank.merge(offered_by: Current.member)
end
