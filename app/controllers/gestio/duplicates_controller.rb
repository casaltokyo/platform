class Gestio::DuplicatesController < Gestio::BaseController
  include RecordWithTexts

  def create
    redirect_to editor_path(@record.duplicate(by: Current.member)), status: :see_other, notice: t(".made")
  end
end
