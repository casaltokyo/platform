class Gestio::PhotoRefusalsController < Gestio::BaseController
  def index
    @refusal = PhotoRefusal.new
    show_list
  end

  def create
    @refusal = PhotoRefusal.new(params.expect(photo_refusal: %i[email_address name]).merge(contact:, source: "message", added_by: Current.member))
    return show_list(status: :unprocessable_content) unless @refusal.save

    redirect_to (@refusal.contact ? gestio_contact_path(@refusal.contact) : gestio_photo_refusals_path), status: :see_other, notice: t(".added")
  end

  private

  def contact = params.dig(:photo_refusal, :contact_id).presence&.then { Contact.find it }

  def show_list(**)
    @standing, @lifted = PhotoRefusal.newest_first.includes(:lifted_by).partition(&:standing?)
    render(:index, **)
  end
end
