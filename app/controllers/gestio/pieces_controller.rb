# A line of a manual or of the plan of an activity. Each kind has a controller of its own that says which fields
# it has.
class Gestio::PiecesController < Gestio::BaseController
  before_action :find_owner
  before_action -> { @piece = pieces.find(params[:id]) }, only: %i[edit update destroy]

  helper_method :list_path

  def create
    @piece = pieces.build(piece_params)
    save_or_show @piece.save
  end

  def edit
  end

  def update
    save_or_show @piece.save_settings(piece_params, read: params[:settings_read], by: Current.member)
  end

  def destroy
    @piece.destroy!
    redirect_to list_path, status: :see_other, notice: t("gestio.pieces.deleted", name: @piece.name)
  end

  private

  def find_owner = @owner = params[:manual_id] ? Manual.find(params[:manual_id]) : Activity.dated.find(params[:activity_id])

  def model = controller_name.classify.constantize
  def pieces = @owner.public_send(controller_name)

  def list_path
    return gestio_manual_path(@owner, anchor: controller_name) if @owner.is_a?(Manual)

    @piece.is_a?(BudgetLine) ? gestio_activity_budget_path(@owner) : gestio_activity_supplies_path(@owner)
  end

  def piece_params = params.expect(model.model_name.param_key => fields)

  # From the number of days and the side of the day that the form asks for.
  def with_days_before(typed)
    days = typed.delete(:days).presence
    typed.merge(days_before: (typed.delete(:side) == "after" && days) ? "-#{days}" : days)
  end

  def save_or_show(saved)
    return render("gestio/pieces/edit", status: :unprocessable_content) unless saved

    redirect_to list_path, status: :see_other, notice: t("gestio.pieces.saved", name: @piece.name)
  end
end
