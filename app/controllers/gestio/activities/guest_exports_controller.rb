class Gestio::Activities::GuestExportsController < Gestio::BaseController
  include OneActivity

  def create
    file = GuestExport.take(GuestList.new(@activity), by: Current.member, allergies: params[:allergies] == "1")
    send_data file, type: SpreadsheetFile::TYPE, filename: "#{t(".file")}-#{@activity.name.parameterize.presence || @activity.id}-#{Date.current}.xlsx"
  end
end
