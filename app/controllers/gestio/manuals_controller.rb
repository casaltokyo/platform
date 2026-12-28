class Gestio::ManualsController < Gestio::BaseController
  before_action -> { @manual = Manual.find(params[:id]) }, only: %i[show update destroy]

  def index
    @series = Series.in_order.includes(:manual)
  end

  def create
    redirect_to gestio_manual_path(Manual.of(Series.find(params.expect(:series_id)))), status: :see_other
  end

  def show
  end

  def update
    return render(:show, status: :unprocessable_content) unless @manual.save_settings(params.expect(manual: %i[notes]), read: params[:settings_read], by: Current.member)

    redirect_to gestio_manual_path(@manual), status: :see_other, notice: t(".saved")
  end

  def destroy
    @manual.destroy!
    redirect_to gestio_manuals_path, status: :see_other, notice: t(".deleted", name: @manual.name)
  end
end
