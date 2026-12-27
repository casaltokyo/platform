class Gestio::Texts::EditionsController < Gestio::BaseController
  include RecordWithTexts

  def index
    @editions = editions.includes(:published_by)
  end

  def show
    @edition = editions.find(params[:id])
  end

  private

  def editions = @record.published_editions(language).order(published_at: :desc)
end
