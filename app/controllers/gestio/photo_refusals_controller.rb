class Gestio::PhotoRefusalsController < Gestio::BaseController
  def index
    @refusal = PhotoRefusal.new
    show_list
  end

  def create
    @refusal = PhotoRefusal.new(params.expect(photo_refusal: %i[contact_id email_address name]).merge(source: "message", added_by: Current.member))
    return show_list(status: :unprocessable_content) unless @refusal.save

    redirect_back_or_to gestio_photo_refusals_path, status: :see_other, notice: t(".added")
  end

  private

  def show_list(**)
    @standing, @lifted = PhotoRefusal.newest_first.includes(:lifted_by).partition(&:standing?)
    render(:index, **)
  end
end
