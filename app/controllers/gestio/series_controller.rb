class Gestio::SeriesController < Gestio::BaseController
  before_action -> { @one = Series.find(params[:id]) }, only: %i[edit update destroy]

  def index
    @one = Series.new
    show_list
  end

  def create
    @one = Series.new(series_params)
    return show_list(status: :unprocessable_content) unless @one.save

    redirect_to gestio_series_index_path, status: :see_other, notice: t("gestio.series.saved", name: @one.name)
  end

  def edit
  end

  def update
    return render(:edit, status: :unprocessable_content) unless @one.save_settings(series_params, read: params[:settings_read], by: Current.member)

    redirect_to gestio_series_index_path, status: :see_other, notice: t("gestio.series.saved", name: @one.name)
  end

  def destroy
    if @one.destroy
      redirect_to gestio_series_index_path, status: :see_other, notice: t(".deleted", name: @one.name)
    else
      redirect_to edit_gestio_series_path(@one), status: :see_other, alert: t(".has_manual")
    end
  end

  private

  def show_list(**)
    @series = Series.in_order.includes(activities: :current_editions)
    render(:index, **)
  end

  def series_params = params.expect(series: %i[name])
end
