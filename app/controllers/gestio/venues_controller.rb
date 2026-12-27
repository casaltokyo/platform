class Gestio::VenuesController < Gestio::BaseController
  before_action -> { @venue = Venue.find(params[:id]) }, only: %i[edit update destroy]

  def index
    @venues = Venue.in_order
  end

  def new
    @venue = Venue.new
  end

  def create
    @venue = Venue.new(venue_params)
    save_or_show :new, @venue.save
  end

  def edit
  end

  def update
    save_or_show :edit, @venue.save_settings(venue_params, read: params[:settings_read], by: Current.member)
  end

  def destroy
    if @venue.destroy
      redirect_to gestio_venues_path, status: :see_other, notice: t(".deleted", name: @venue.name_ca)
    else
      redirect_to edit_gestio_venue_path(@venue), status: :see_other, alert: t(".in_use")
    end
  end

  private

  def venue_params = params.expect(venue: %i[address meeting_point_ca meeting_point_ja name_ca name_ja station_ca station_ja])

  def save_or_show(form, saved)
    return render(form, status: :unprocessable_content) unless saved

    redirect_to gestio_venues_path, status: :see_other, notice: t("gestio.venues.saved", name: @venue.name_ca)
  end
end
