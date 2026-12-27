# Somebody has compared a translation with the text it comes from, and it is up to date.
class Gestio::Texts::SourceChecksController < Gestio::BaseController
  include RecordWithTexts
  include SavesTexts

  def update
    confirmed = @record.confirm_translation(language, seen: params[:seen], source: params[:source])
    redirect_to editor_path, status: :see_other, **(confirmed ? {notice: t(".done")} : {alert: t(".changed_again")})
  end
end
