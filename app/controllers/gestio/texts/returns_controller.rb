class Gestio::Texts::ReturnsController < Gestio::BaseController
  include RecordWithTexts

  def create
    return redirect_to(editor_path, status: :see_other, alert: @record.why_needed) unless @record.publishable?

    edition = @record.published_editions(language).archived.find(params[:edition_id])

    if edition.publish_again(by: Current.member)
      redirect_to editor_path, status: :see_other, notice: helpers.text_words("returns.create.done")
    else
      redirect_to editor_path, status: :see_other, alert: [helpers.text_words("returns.create.refused"), *edition.blocks.flat_map { it.errors.map(&:message) }.uniq].join(" ")
    end
  end
end
