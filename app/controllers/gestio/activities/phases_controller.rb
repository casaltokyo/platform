class Gestio::Activities::PhasesController < Gestio::BaseController
  include RecordWithTexts

  def update
    phase = params.expect(:phase)
    if @record.enter(phase, by: Current.member, seen: params.fetch(:seen))
      redirect_to editor_path, status: :see_other, notice: @record.visible? ? t(phase, scope: "gestio.activities.phases.done") : t("gestio.texts.publications.update.published_unseen")
    elsif @record.errors.of_kind?(:phase, :people)
      redirect_to polymorphic_path([:gestio, @record, :text, :photo_check], text_language: @record.first_text.language), status: :see_other
    else
      redirect_to editor_path, status: :see_other, alert: @record.errors[:phase].first
    end
  end
end
