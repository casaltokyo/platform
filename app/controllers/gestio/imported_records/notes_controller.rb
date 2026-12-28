class Gestio::ImportedRecords::NotesController < Gestio::BaseController
  def destroy
    looked_at = ImportedRecord.find(params[:imported_record_id]).looked_at(digest: params[:digest])
    redirect_to gestio_imported_records_path, status: :see_other, **(looked_at ? {notice: t(".done")} : {alert: t("gestio.imported_records.changed")})
  end
end
