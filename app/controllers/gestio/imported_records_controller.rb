class Gestio::ImportedRecordsController < Gestio::BaseController
  def index
    rows = ImportedRecord.to_look_at
    @imported_records = one_page(rows.includes(record: :current_editions), total: rows.count)
  end

  def show
    @imported_record = ImportedRecord.undecided.find(params[:id])
  end
end
