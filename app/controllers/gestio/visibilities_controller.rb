class Gestio::VisibilitiesController < Gestio::BaseController
  include RecordWithTexts

  def create = change(hidden_at: nil)
  def destroy = change(hidden_at: Time.current)

  private

  def change(**attributes)
    saved = @record.update(attributes)
    redirect_to editor_path, status: :see_other, **(saved ? {notice: t(".done")} : {alert: @record.errors[:hidden_at].first})
  end
end
