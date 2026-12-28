class Gestio::Texts::ReturnsController < Gestio::BaseController
  include RecordWithTexts

  def create
    edition = @record.published_editions(language).archived.find(params[:edition_id])

    if @record.publishable? && edition.publish_again(by: Current.member)
      redirect_to editor_path, status: :see_other, notice: helpers.text_words("returns.create.done")
    elsif edition.errors.of_kind?(:base, :people)
      redirect_to polymorphic_path([:gestio, @record, :text, :photo_check], text_language: language, edition_id: edition), status: :see_other
    else
      redirect_to editor_path, status: :see_other, alert: [helpers.text_words("returns.create.refused"), *reasons(edition)].join(" ")
    end
  end

  private

  def reasons(edition)
    return edition.blocks.flat_map { it.errors.map(&:message) }.uniq if @record.publishable?

    [(@record.why_needed if @record.needed?)].compact
  end
end
