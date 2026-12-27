class Gestio::Texts::ReturnsController < Gestio::BaseController
  include RecordWithTexts

  def create
    @record.published_editions(language).archived.find(params[:edition_id]).publish_again(by: Current.member)
    redirect_to editor_path, status: :see_other, notice: t(".done")
  end
end
