class Gestio::Texts::PublicationsController < Gestio::BaseController
  include RecordWithTexts
  include SavesTexts

  # Publishes what is on the screen, saved or not.
  def update
    # Its kind can change in the settings while this text is open.
    return refuse_text("no_page", status: :unprocessable_content) unless @record.has_page?

    published = @record.transaction do
      @edition = save_text
      @edition.publish(by: Current.member)
    end

    if published
      redirect_to editor_path, status: :see_other, notice: t(@record.reload.visible? ? ".published" : ".published_unseen")
    else
      render "gestio/texts/saved", formats: :turbo_stream, status: :unprocessable_content
    end
  end

  def destroy
    return redirect_to(editor_path, status: :see_other, alert: t("gestio.refusals.needed")) if @record.home?

    @record.withdraw(language, seen: params[:live])
    redirect_to editor_path, status: :see_other, notice: t(".withdrawn")
  rescue Edition::Conflict => conflict
    # The draft on the screen may still be saved.
    refuse_text "changed", status: :precondition_failed, edition: conflict.edition
  end
end
