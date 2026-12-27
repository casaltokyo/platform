class Gestio::Manuals::SourcesController < Gestio::BaseController
  include OneManualSource

  skip_before_action :find_source, only: :create

  def show
  end

  def create
    @manual = Manual.find(params[:manual_id])
    @source = @manual.sources.new(link: params.expect(manual_source: [:link])[:link])
    return redirect_to(gestio_manual_path(@manual, anchor: "sources"), status: :see_other, alert: t(".wrong_link")) unless @source.save

    redirect_to gestio_manual_source_path(@manual, @source), status: :see_other
  end

  def destroy
    @source.destroy!
    redirect_to gestio_manual_path(@manual), status: :see_other, notice: t(".deleted")
  end
end
