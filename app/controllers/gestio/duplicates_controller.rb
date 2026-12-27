class Gestio::DuplicatesController < Gestio::BaseController
  include RecordWithTexts

  def create
    copy = @record.duplicate(by: Current.member, **what_changes)
    redirect_to editor_path(copy), status: :see_other, notice: t(".made")
  end

  private

  def what_changes = @record.is_a?(Activity) ? {starts_at: Time.zone.parse(params.expect(:starts_at)) || raise(ActionController::BadRequest)} : {}
end
