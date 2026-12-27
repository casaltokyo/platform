class Gestio::DuplicatesController < Gestio::BaseController
  include RecordWithTexts

  def create
    asked = @record.class.asked_to_duplicate.index_with { params.expect(it) }
    copy = @record.duplicate(by: Current.member, **asked)
    redirect_to editor_path(copy), status: :see_other, notice: t(".made")
  end
end
