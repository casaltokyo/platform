class Gestio::OutsideEntities::LinksController < Gestio::BaseController
  before_action -> { @entity = OutsideEntity.find(params[:outside_entity_id]) }

  def create
    link = @entity.personal_links.new(task: OutsideEntity::LINK_TASK, person: params[:person], expires_at: OutsideEntity.links_end_at)
    if link.save
      redirect_to gestio_outside_entity_path(@entity), status: :see_other, notice: t(".made", person: link.person)
    else
      redirect_to gestio_outside_entity_path(@entity), status: :see_other, alert: t(".no_person")
    end
  end

  def destroy
    link = @entity.usable_links.find(params[:id])
    link.cancel(by: Current.member)
    redirect_to gestio_outside_entity_path(@entity), status: :see_other, notice: t(".cancelled", person: link.person)
  end
end
