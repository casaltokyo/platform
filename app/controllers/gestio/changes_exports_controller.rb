class Gestio::ChangesExportsController < Gestio::BaseController
  def index
    @export = ChangesExport.new
  end

  def create
    @export = ChangesExport.new(params.permit(:list, :since).merge(member: Current.member))
    file = @export.take
    return render(:index, status: :unprocessable_content) unless file

    send_data file, type: SpreadsheetFile::TYPE, filename: "#{t(@export.list, scope: "gestio.changes_exports.lists").parameterize}-#{@export.since.to_date}.xlsx"
  end
end
