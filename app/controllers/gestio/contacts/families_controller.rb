class Gestio::Contacts::FamiliesController < Gestio::BaseController
  def create
    redirect_to gestio_family_path(Contact.find(params[:contact_id]).join_or_begin_family), status: :see_other
  end
end
