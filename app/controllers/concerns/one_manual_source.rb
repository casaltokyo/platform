# For what is done with one file of Drive on the way to a manual.
module OneManualSource
  extend ActiveSupport::Concern

  included do
    before_action :find_source
  end

  private

  def find_source
    @manual = Manual.find(params[:manual_id])
    @source = @manual.sources.find(params[:source_id] || params[:id])
  end

  def back_to_source(alert: nil) = redirect_to(gestio_manual_source_path(@manual, @source), status: :see_other, alert:)
end
