class Gestio::ImportedRecords::NotesController < Gestio::BaseController
  def destroy
    ImportedRecord.find(params[:imported_record_id]).update! notes: nil
    redirect_to gestio_imported_records_path, status: :see_other, notice: t(".done")
  end
end
