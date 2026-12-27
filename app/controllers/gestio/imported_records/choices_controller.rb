class Gestio::ImportedRecords::ChoicesController < Gestio::BaseController
  before_action -> { @imported_record = ImportedRecord.find(params[:imported_record_id]) }

  def create
    return changed unless @imported_record.take_theirs(by: Current.member, seen: params[:seen], digest: params[:digest])

    redirect_to polymorphic_path([:gestio, @imported_record.record, :text], language: @imported_record.language), status: :see_other, notice: t(".done")
  rescue Edition::Conflict
    changed
  end

  def destroy
    return changed unless @imported_record.keep_ours(seen: params[:seen], digest: params[:digest])

    redirect_to gestio_imported_records_path, status: :see_other, notice: t(".done")
  end

  private

  def changed = redirect_to(gestio_imported_records_path, status: :see_other, alert: t("gestio.imported_records.changed"))
end
