class Gestio::OutsideEntitiesController < Gestio::BaseController
  before_action -> { @entity = OutsideEntity.find(params[:id]) }, only: %i[show update destroy]

  def index
    @entity = OutsideEntity.new
    show_list
  end

  def create
    @entity = OutsideEntity.new(entity_params)
    return show_list(status: :unprocessable_content) unless @entity.save

    redirect_to gestio_outside_entity_path(@entity), status: :see_other
  end

  def show
    show_entity
  end

  def update
    return show_entity(status: :unprocessable_content) unless @entity.save_settings(entity_params, read: params[:settings_read], by: Current.member)

    redirect_to gestio_outside_entity_path(@entity), status: :see_other, notice: t(".saved")
  end

  def destroy
    if @entity.destroy
      redirect_to gestio_outside_entities_path, status: :see_other, notice: t(".deleted", name: @entity.name)
    else
      redirect_to gestio_outside_entity_path(@entity), status: :see_other, alert: t(".in_use")
    end
  end

  private

  def show_list(**)
    @entities = OutsideEntity.in_order
    render(:index, **)
  end

  def show_entity(**)
    @expenses = one_page(@entity.expenses.for_list.latest_first, total: @entity.expenses.count)
    render(:show, **)
  end

  def entity_params = params.expect(outside_entity: %i[name])
end
