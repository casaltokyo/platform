class Gestio::FamiliesController < Gestio::BaseController
  LATEST = 20

  def show
    @family = Family.find(params[:id])
    @children = @family.children.oldest_first
    @adults = @family.contacts.in_order
    @access_records = AccessRecord.where(child: @children).includes(:member).newest_first.limit(LATEST)
  end
end
